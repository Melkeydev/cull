import Foundation
import Testing
@testable import CullCore

@Suite struct UndoTests {
    @Test func aRemovalCanBePutBackExactlyWhereItWas() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = try box.makeApp("Gone.app", bundleID: "com.acme.gone")
        let prefs = try box.touch("Preferences/com.acme.gone.plist", in: box.userLibrary)
        let cache = try box.touch("Caches/com.acme.gone/data", in: box.userLibrary).deletingLastPathComponent()
        let remover = Remover(policy: box.policy, trasher: FakeTrasher(in: box), runningBundles: { [] })

        let report = await remover.remove([
            RemovalRequest(app: app, name: "Gone", bytes: 42, leftovers: [prefs, cache]),
        ])
        let receipt = try #require(report.receipts.first)
        #expect(receipt.appName == "Gone")
        #expect(receipt.bytes == 42)
        #expect(receipt.items.map(\.original) == [app, prefs, cache])
        #expect(receipt.canRestore)
        #expect(!FileManager.default.fileExists(atPath: app.path))

        let failures = await remover.restore(receipt)
        #expect(failures.isEmpty)
        #expect(FileManager.default.fileExists(atPath: app.appending(path: "Contents/Info.plist").path))
        #expect(FileManager.default.fileExists(atPath: prefs.path))
        #expect(FileManager.default.fileExists(atPath: cache.appending(path: "data").path))
        #expect(!receipt.canRestore)
    }

    @Test func noReceiptForAnAppThatStayed() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = try box.makeApp("Stuck.app", bundleID: "com.acme.stuck")
        let remover = Remover(policy: box.policy, trasher: FakeTrasher(in: box, refuse: [app]), runningBundles: { [] })
        #expect(await remover.remove([RemovalRequest(app: app, leftovers: [])]).receipts.isEmpty)
    }

    @Test func restoreRefusesDestinationsOutsideThePolicy() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let remover = Remover(policy: box.policy, trasher: FakeTrasher(in: box), runningBundles: { [] })
        let planted = try box.touch(".Trash/evil", in: box.root)
        let outside = box.root.appending(path: "Home/Documents/evil.app")
        let notTrash = try box.touch("Elsewhere/Fine.app/x", in: box.root).deletingLastPathComponent()

        let escaping = Receipt(appName: "Evil", bytes: 0, items: [.init(original: outside, trashed: planted)])
        #expect(await remover.restore(escaping).keys.contains(outside))
        #expect(!FileManager.default.fileExists(atPath: outside.path))

        let target = box.apps.appending(path: "Fine.app")
        let fromElsewhere = Receipt(appName: "Fine", bytes: 0, items: [.init(original: target, trashed: notTrash)])
        #expect(await remover.restore(fromElsewhere).keys.contains(target))
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }

    @Test func receiptsSurviveASaveAndLoad() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let store = ReceiptStore(file: box.root.appending(path: "Support/Cull/receipts.json"))
        #expect(store.load().isEmpty)
        let receipt = Receipt(appName: "A", bytes: 7, items: [
            .init(original: box.apps.appending(path: "A.app"), trashed: box.root.appending(path: ".Trash/A.app")),
        ])
        store.save([receipt])
        #expect(store.load() == [receipt])
    }

    /// The real thing, on a throwaway file: into the user's Trash and straight back out.
    @Test func systemTrasherRoundTripsThroughTheRealTrash() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let file = try box.touch("cull-undo-test-\(UUID().uuidString).txt", in: box.root)

        let outcome = await SystemTrasher().trash([file])
        let trashed = try #require(outcome.locations[file])
        #expect(outcome.failed.isEmpty)
        #expect(RemovalPolicy().permitsTrashItem(trashed))
        #expect(!FileManager.default.fileExists(atPath: file.path))

        let failures = await SystemTrasher().putBack([.init(original: file, trashed: trashed)])
        #expect(failures.isEmpty)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }
}
