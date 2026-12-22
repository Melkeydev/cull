import Foundation
import Testing
@testable import CullCore

@Suite struct RemovalSafetyTests {
    @Test(arguments: [false, true])
    func keepsSharedFilesWhenOneCopyIsRefusedOrRunning(running: Bool) async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let id = "com.acme.editor"
        let first = try box.makeApp("Editor.app", bundleID: id)
        let second = try box.makeApp("Editor Copy.app", bundleID: id)
        let prefs = try box.touch("Preferences/\(id).plist", in: box.userLibrary)
        let copies = [box.app("Editor", id: id), box.app("Editor Copy", id: id)]
        let found = box.finder.find(for: copies, installed: copies)
        // The review assigns the shared file to the copy that *will* move.
        let files = try #require(found[first]?.map(\.url))
        #expect(files == [prefs])
        #expect(found[second] == nil)

        let remover = Remover(policy: box.policy, trasher: FakeTrasher(in: box, refuse: running ? [] : [second]),
                              runningBundles: { running ? [second.path] : [] })
        let bytes = DiskSize.of(first)
        let result = await remover.remove([
            RemovalRequest(app: first, bytes: bytes + 100, leftovers: files),
            RemovalRequest(app: second, leftovers: []),
        ])
        #expect(result.removed == [first])
        #expect(result.failed[second]?.contains("kept all related files") == true)
        #expect(result.receipts.count == 1)
        let receipt = try #require(result.receipts.first)
        #expect(receipt.items.map(\.original) == [first])
        #expect(receipt.bytes == bytes)
        #expect(FileManager.default.fileExists(atPath: second.path))
        #expect(FileManager.default.fileExists(atPath: prefs.path))
        #expect(await remover.restore(receipt).isEmpty)
        #expect(FileManager.default.fileExists(atPath: first.path))
    }

    @Test func twoConfirmedMovesReleaseSharedDataOnlyOnce() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let first = try box.makeApp("First.app", bundleID: "com.acme.editor")
        let second = try box.makeApp("Second.app", bundleID: "com.acme.editor")
        let prefs = try box.touch("Preferences/com.acme.editor.plist", in: box.userLibrary)
        let remover = Remover(policy: box.policy, trasher: FakeTrasher(in: box), runningBundles: { [] })
        let result = await remover.remove([
            RemovalRequest(app: first, leftovers: [prefs]), RemovalRequest(app: second, leftovers: [prefs]),
        ])
        #expect(result.failed.isEmpty)
        #expect(result.removed == [first, second, prefs])
        #expect(result.receipts.map { $0.items.map(\.original) } == [[first, prefs], [second]])
    }

    @Test func unconfirmedBundleMovesLeaveFilesInPlace() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = try box.makeApp("Example.app", bundleID: "com.acme.example")
        let prefs = try box.touch("Preferences/com.acme.example.plist", in: box.userLibrary)
        let destination = try box.touch(".Trash/Example.app/x", in: box.root).deletingLastPathComponent()
        let request = RemovalRequest(app: app, leftovers: [prefs])

        // Missing Finder output, an app that still exists and contradictory output.
        for response in [TrashOutcome(), TrashOutcome(locations: [app: destination]),
                         TrashOutcome(locations: [app: destination], failed: [app: "Cancelled"])] {
            let remover = Remover(policy: box.policy, trasher: FixedResponse(response: response), runningBundles: { [] })
            let result = await remover.remove([request])
            #expect(result.removed.isEmpty)
            #expect(Set(result.failed.keys) == [app])
            #expect(result.receipts.isEmpty)
            #expect(FileManager.default.fileExists(atPath: prefs.path))
        }
    }

    @Test func aMissingSourceAndMissingTrashItemDoNotConfirmRemoval() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = box.apps.appending(path: "Example.app")
        let prefs = try box.touch("Preferences/com.acme.example.plist", in: box.userLibrary)
        let destination = box.policy.userTrash.appending(path: "Example.app")
        let reply = FixedResponse(response: TrashOutcome(locations: [app: destination]))
        let remover = Remover(policy: box.policy, trasher: reply, runningBundles: { [] })
        let result = await remover.remove([RemovalRequest(app: app, leftovers: [prefs])])
        #expect(result.failed[app]?.contains("Check Finder") == true)
        #expect(result.removed.isEmpty)
        #expect(result.receipts.isEmpty)
        #expect(FileManager.default.fileExists(atPath: prefs.path))
    }

    @Test func failedLeftoversStayOutOfTheReceiptAndByteCount() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = try box.makeApp("Example.app", bundleID: "com.acme.example")
        let prefs = try box.touch("Preferences/com.acme.example.plist", in: box.userLibrary)
        let log = try box.touch("Logs/com.acme.example", in: box.userLibrary)
        let expected = DiskSize.of(app) + DiskSize.of(prefs)
        let remover = Remover(policy: box.policy, trasher: FakeTrasher(in: box, refuse: [log]), runningBundles: { [] })
        let result = await remover.remove([RemovalRequest(app: app, bytes: expected + 100, leftovers: [prefs, log])])
        let receipt = try #require(result.receipts.first)
        #expect(result.removed == [app, prefs])
        #expect(Set(result.failed.keys) == [log])
        #expect(receipt.items.map(\.original) == [app, prefs])
        #expect(receipt.bytes == expected)
        #expect(FileManager.default.fileExists(atPath: log.path))
    }

    @Test func refusesAppAndLibraryLinksIncludingParentsSwappedAfterReview() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let manager = FileManager.default
        let other = box.root.appending(path: "Elsewhere")
        let outsideApp = try box.touch("Example.app/Contents/Info.plist", in: other)
        let outsidePrefs = try box.touch("com.acme.example.plist", in: other)
        let suite = box.apps.appending(path: "Suite")
        let linkedApp = box.apps.appending(path: "Example.app")
        try manager.createSymbolicLink(at: suite, withDestinationURL: other)
        try manager.createSymbolicLink(at: linkedApp, withDestinationURL: other.appending(path: "Example.app"))
        let nestedApp = suite.appending(path: "Example.app")
        let remover = Remover(policy: box.policy, trasher: FakeTrasher(in: box), runningBundles: { [] })
        let refused = await remover.remove([linkedApp, nestedApp].map { RemovalRequest(app: $0, leftovers: []) })
        #expect(Set(refused.failed.keys) == [linkedApp, nestedApp])
        #expect(refused.removed.isEmpty)
        #expect(manager.fileExists(atPath: outsideApp.path))

        let app = try box.makeApp("Editor.app", bundleID: "com.acme.example")
        let info = box.app("Editor", id: "com.acme.example")
        let prefs = try box.touch("Preferences/ByHost/com.acme.example.plist", in: box.userLibrary)
        let selected = try #require(box.finder.find(for: [info], installed: [info])[app]?.map(\.url))
        #expect(selected == [prefs])
        let parent = prefs.deletingLastPathComponent()
        try manager.moveItem(at: parent, to: box.root.appending(path: "Old Preferences"))
        try manager.createSymbolicLink(at: parent, withDestinationURL: other)
        #expect(box.finder.find(for: [info], installed: [info]).isEmpty)
        let result = await remover.remove([RemovalRequest(app: app, leftovers: selected)])
        #expect(result.removed == [app])
        #expect(Set(result.failed.keys) == [prefs])
        #expect(manager.fileExists(atPath: outsidePrefs.path))
    }

    @Test func restoreRejectsLinkedDestinationsAndUnauthorisedTrashPaths() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let manager = FileManager.default
        let other = box.root.appending(path: "Elsewhere")
        let planted = try box.touch(".Trash/Example.app/x", in: other).deletingLastPathComponent()
        let app = box.apps.appending(path: "Example.app")
        let suite = box.apps.appending(path: "Suite")
        try manager.createSymbolicLink(at: suite, withDestinationURL: other)
        let source = try box.touch(".Trash/Example.app/x", in: box.root).deletingLastPathComponent()
        let link = box.policy.userTrash.appending(path: "Link.app")
        try manager.createSymbolicLink(at: link, withDestinationURL: planted)
        let remover = Remover(policy: box.policy, trasher: FakeTrasher(in: box), runningBundles: { [] })
        for (target, from) in [(suite.appending(path: "Example.app"), source), (app, planted), (app, link)] {
            let receipt = Receipt(appName: "Example", bytes: 0, items: [.init(original: target, trashed: from)])
            #expect(await remover.restore(receipt).keys.contains(target))
            #expect(manager.fileExists(atPath: from.path))
            #expect(!manager.fileExists(atPath: target.path))
        }
        let caches = box.userLibrary.appending(path: "Caches")
        try manager.createSymbolicLink(at: caches, withDestinationURL: other)
        let cache = caches.appending(path: "com.acme.example")
        let trashed = try box.touch(".Trash/com.acme.example", in: box.root)
        let receipt = Receipt(appName: "Example", bytes: 0, items: [
            .init(original: app, trashed: source), .init(original: cache, trashed: trashed),
        ])
        #expect(await remover.restore(receipt).keys.contains(cache))
        #expect(manager.fileExists(atPath: app.path))
        #expect(manager.fileExists(atPath: trashed.path))
        #expect(!manager.fileExists(atPath: cache.path))
    }

    private struct FixedResponse: Trasher {
        let response: TrashOutcome
        func trash(_ urls: [URL]) async -> TrashOutcome { response }
        func putBack(_ items: [Receipt.Item]) async -> [URL: String] { [:] }
    }
}
