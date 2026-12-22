import Foundation
import Testing
@testable import CullCore

@Suite struct ReceiptIdentityTests {
    private let id = "com.example.editor"

    @Test(arguments: [true, false])
    func reusingATrashPathNeverRestoresTheReplacement(bundle: Bool) async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = try box.makeApp("Editor.app", bundleID: id)
        let prefs = try box.touch("Preferences/\(id).plist", in: box.userLibrary)
        let remover = Remover(policy: box.policy, trasher: FakeTrasher(in: box), runningBundles: { [] })
        let report = await remover.remove([RemovalRequest(app: app, leftovers: [prefs])])
        let store = ReceiptStore(file: box.root.appending(path: "receipts.json"))
        store.save(report.receipts)

        let receipt = try #require(report.receipts.first)
        let path = try #require(receipt.items.first { $0.original == (bundle ? app : prefs) }?.trashed)
        let replacement = try bundle ? box.makeApp("Copy.app", bundleID: id) : box.touch("Copy.plist", in: box.root)
        let manager = FileManager.default
        try manager.moveItem(at: path, to: box.root.appending(path: "Aside"))
        try manager.moveItem(at: replacement, to: path)

        let reloaded = try #require(store.load().first)
        #expect(reloaded == receipt)
        #expect(!reloaded.requiresManualRestore)
        #expect(reloaded.canRestore == !bundle)
        #expect(!reloaded.locationsInTrash(under: box.policy).contains(path))
        let failures = await remover.restore(reloaded)
        #expect(Set(failures.keys) == (bundle ? [app, prefs] : [prefs]))
        #expect(manager.fileExists(atPath: path.path))
        #expect(manager.fileExists(atPath: app.path) == !bundle)
        #expect(!manager.fileExists(atPath: prefs.path))
    }

    @Test func reinstallingAnAppKeepsItsOldFilesInTheTrash() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = try box.makeApp("Editor.app", bundleID: id)
        let prefs = try box.touch("Preferences/\(id).plist", in: box.userLibrary)
        let remover = Remover(policy: box.policy, trasher: FakeTrasher(in: box), runningBundles: { [] })
        let report = await remover.remove([RemovalRequest(app: app, leftovers: [prefs])])
        let receipt = try #require(report.receipts.first)
        try box.makeApp("Editor.app", bundleID: id)
        #expect(!receipt.canRestore)
        #expect(Set(await remover.restore(receipt).keys) == [app, prefs])
        #expect(receipt.items.allSatisfy { FileManager.default.fileExists(atPath: $0.trashed.path) })
        #expect(!FileManager.default.fileExists(atPath: prefs.path))
    }

    @Test func oldReceiptsRemainListedWithoutClaimingTheCurrentTrashItem() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = box.apps.appending(path: "Editor.app")
        let path = try box.touch(".Trash/Editor.app/x", in: box.root).deletingLastPathComponent()
        let store = ReceiptStore(file: box.root.appending(path: "receipts.json"))
        let legacy: [String: Any] = [
            "id": UUID().uuidString, "date": 0, "appName": "Editor", "bytes": 7,
            "items": [["original": app.absoluteString, "trashed": path.absoluteString]],
        ]
        try JSONSerialization.data(withJSONObject: [legacy]).write(to: store.file)
        let receipt = try #require(store.load().first)
        #expect(receipt.canRestore)
        #expect(receipt.requiresManualRestore)
        store.save([receipt])
        let remover = Remover(policy: box.policy, trasher: FakeTrasher(in: box), runningBundles: { [] })
        let reloaded = try #require(store.load().first)
        #expect(reloaded.requiresManualRestore)
        #expect(reloaded.locationsInTrash(under: box.policy) == [path])
        var other = box.policy
        other.userTrash = box.root.appending(path: "Elsewhere")
        #expect(reloaded.locationsInTrash(under: other).isEmpty)
        #expect(await remover.restore(reloaded).keys.contains(app))
        #expect(!FileManager.default.fileExists(atPath: app.path))
        #expect(FileManager.default.fileExists(atPath: path.path))
        try box.makeApp("Editor.app", bundleID: id)
        #expect(!reloaded.canRestore)
    }

    @Test(arguments: [true, false])
    func rejectsSwappedFinderDestinations(bundles: Bool) async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = try box.makeApp("One/Editor.app", bundleID: id)
        let first = try box.touch("Caches/\(id)", in: box.userLibrary)
        let second = try box.touch("Logs/\(id)", in: box.userLibrary)
        var requests = [RemovalRequest(app: app, leftovers: [first, second])]
        if bundles {
            let copy = try box.makeApp("Two/Editor.app", bundleID: id)
            requests.append(RemovalRequest(app: copy, leftovers: []))
        }
        let fake = MisleadingFinder(base: FakeTrasher(in: box))
        let remover = Remover(policy: box.policy, trasher: fake, runningBundles: { [] })
        let report = await remover.remove(requests)
        #expect(Set(report.failed.keys) == Set(bundles ? requests.map(\.app) : [first, second]))
        #expect(report.removed == (bundles ? [] : [app]))
        #expect(report.receipts.flatMap(\.items).map(\.original) == report.removed)
        for file in [first, second] {
            #expect(FileManager.default.fileExists(atPath: file.path) == bundles)
        }
    }

    @Test func aSilentPutBackDoesNotConfirmAnUndo() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = try box.makeApp("Editor.app", bundleID: id)
        let fake = MisleadingFinder(base: FakeTrasher(in: box))
        let remover = Remover(policy: box.policy, trasher: fake, runningBundles: { [] })
        let report = await remover.remove([RemovalRequest(app: app, leftovers: [])])
        let receipt = try #require(report.receipts.first)
        #expect(await remover.restore(receipt).keys.contains(app))
        #expect(receipt.canRestore)
    }

    private struct MisleadingFinder: Trasher {
        let base: FakeTrasher
        func trash(_ urls: [URL]) async -> TrashOutcome {
            var result = await base.trash(urls)
            if urls.count == 2 {
                let actual = result.locations
                result.locations[urls[0]] = actual[urls[1]]
                result.locations[urls[1]] = actual[urls[0]]
            }
            return result
        }

        func putBack(_ items: [Receipt.Item]) async -> [URL: String] { [:] }
    }
}
