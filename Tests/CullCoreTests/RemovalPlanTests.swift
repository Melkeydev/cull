import Foundation
import Testing
@testable import CullCore

@Suite struct RemovalPlanTests {
    private func file(_ category: String, _ bytes: Int64, system: Bool = false, name: String = "Example") -> RemovalPlan.Item {
        let root = system ? "/Library" : "/Users/example/Library"
        let url = URL(filePath: "\(root)/\(category)/\(name)")
        return .init(leftover: Leftover(url: url, category: category, isSystem: system), size: bytes)
    }

    private func plan() -> RemovalPlan {
        // Same display name, two distinct paths.
        let a = AppInfo(url: URL(filePath: "/Applications/Example.app"), name: "Example", bundleID: "org.example.a", size: 100)
        let b = AppInfo(url: URL(filePath: "/Applications/Tools/Example.app"), name: "Example", bundleID: "org.example.b", size: 200)
        return RemovalPlan(entries: [
            .init(app: a, items: [file("Application Support", 500), file("Caches", 10), file("Caches", 20, system: true)]),
            .init(app: b, items: [file("Preferences", 5), file("Caches", 30, name: "org.example.b"), file("Logs", 1)]),
        ])
    }

    @Test func newReviewIncludesOnlyTheActualBundles() {
        let review = plan()
        #expect(review.includedCount == 0)
        #expect(review.totalBytes == 300)
        #expect(review.requests.map(\.app) == review.entries.map(\.app.url))
        #expect(review.requests.map(\.bytes) == [100, 200])
        #expect(review.requests.allSatisfy { $0.leftovers.isEmpty })
        #expect(!review.needsPassword)
        #expect(RemovalPlan(entries: []).requests.isEmpty)
    }

    @Test func cacheShortcutLeavesManualChoicesAndSystemCachesAlone() {
        var review = plan()
        review.entries[0].items[0].isIncluded = true
        review.entries[1].items[1].isIncluded = true
        #expect(review.userCaches.count == 2)
        review.setUserCachesIncluded(true)
        #expect(review.includedCount == 3)
        #expect(review.requests.map(\.bytes) == [610, 230])
        #expect(review.totalBytes == 840)
        #expect(!review.needsPassword)
        #expect(review.requests[0].leftovers == review.entries[0].items.prefix(2).map(\.id))
        #expect(review.requests[1].leftovers == [review.entries[1].items[1].id])
        review.entries[0].items[2].isIncluded = true
        #expect(review.needsPassword)
        review.setUserCachesIncluded(false)
        #expect(review.totalBytes == 820)
        #expect(review.entries.map(\.includedCount) == [2, 0])
        #expect(review.needsPassword)
        review.keepAllFiles()
        #expect(review.includedCount == 0)
        #expect(!review.needsPassword)
        #expect(review.totalBytes == 300)
    }

    @Test func anAppCanRequireAPasswordOnItsOwn() {
        let app = AppInfo(url: URL(filePath: "/Applications/Owned.app"), name: "Owned", bundleID: nil, needsAdmin: true)
        let review = RemovalPlan(entries: [.init(app: app, items: [])])
        #expect(review.needsPassword)
        #expect(review.userCaches.isEmpty)
    }

    @Test func uncheckedItemsStayInPlaceThroughRemovalAndUndo() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let id = "org.example.one"
        let bundle = try box.makeApp("Example.app", bundleID: id)
        let prefs = try box.touch("Preferences/\(id).plist", in: box.userLibrary)
        let cache = try box.touch("Caches/\(id)/offline", in: box.userLibrary)
        let data = try box.touch("Application Support/Example/work", in: box.userLibrary)
        let app = AppInfo(url: bundle, name: "Example", bundleID: id, size: DiskSize.of(bundle))
        let matches = try #require(box.finder.find(for: [app], installed: [app])[bundle])
        #expect(matches.count == 3)
        let items = matches.map { RemovalPlan.Item(leftover: $0, size: DiskSize.of($0.url)) }
        var review = RemovalPlan(entries: [.init(app: app, items: items)])
        let remover = Remover(policy: box.policy, trasher: FakeTrasher(in: box), runningBundles: { [] })

        for includeCaches in [false, true] {
            if includeCaches { review.setUserCachesIncluded(true) }
            let report = await remover.remove(review.requests)
            let receipt = try #require(report.receipts.first)
            #expect(report.failed.isEmpty)
            #expect(receipt.items.count == (includeCaches ? 2 : 1))
            #expect(receipt.bytes == review.totalBytes)
            #expect(FileManager.default.fileExists(atPath: cache.path) == !includeCaches)
            #expect(FileManager.default.fileExists(atPath: prefs.path))
            #expect(FileManager.default.fileExists(atPath: data.path))
            #expect(await remover.restore(receipt).isEmpty)
            #expect(FileManager.default.fileExists(atPath: bundle.path))
            #expect(FileManager.default.fileExists(atPath: cache.path))
        }
    }
}
