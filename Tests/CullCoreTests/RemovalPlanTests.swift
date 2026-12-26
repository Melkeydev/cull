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

    @Test func newReviewIncludesAllMatchedPathsForEachSelectedApp() {
        let review = plan()
        #expect(review.includedCount == 6)
        #expect(review.totalBytes == 866)
        #expect(review.requests.map(\.app) == review.entries.map(\.app.url))
        #expect(review.requests.map(\.bytes) == [630, 236])
        #expect(review.requests.map(\.leftovers) == review.entries.map { $0.items.map(\.id) })
        #expect(review.needsPassword)
        #expect(RemovalPlan(entries: []).requests.isEmpty)
    }

    @Test func appsOnlyAndIncludeAllChangeFilesWithoutChangingTheApps() {
        var review = plan()
        let original = review.requests
        review.setAllFilesIncluded(false)
        #expect(review.includedCount == 0)
        #expect(review.totalBytes == 300)
        #expect(review.requests.map(\.app) == original.map(\.app))
        #expect(review.requests.map(\.bytes) == [100, 200])
        #expect(review.requests.allSatisfy { $0.leftovers.isEmpty })
        #expect(!review.needsPassword)
        review.setAllFilesIncluded(true)
        #expect(review.requests.map(\.leftovers) == original.map(\.leftovers))
        #expect(review.totalBytes == 866)
        #expect(review.needsPassword)
    }

    @Test func cacheShortcutLeavesManualChoicesAndSystemCachesAlone() {
        var review = plan()
        review.setAllFilesIncluded(false)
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
        review.setAllFilesIncluded(false)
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

    @Test(arguments: ["default", "keep support", "app only"])
    func reviewedFilesMoveAndUndoTogether(choice: String) async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let id = "org.example.one"
        let bundle = try box.makeApp("Example.app", bundleID: id)
        let prefs = try box.touch("Preferences/\(id).plist", in: box.userLibrary)
        let cache = try box.touch("Caches/\(id)/offline", in: box.userLibrary)
        let data = try box.touch("Application Support/Example/work", in: box.userLibrary)
        let unrelated = try box.touch("Caches/\(id)More/offline", in: box.userLibrary)
        let app = AppInfo(url: bundle, name: "Example", bundleID: id, version: "1.2", size: DiskSize.of(bundle))
        let matches = try #require(box.finder.find(for: [app], installed: [app])[bundle])
        #expect(matches.count == 3)
        let items = matches.map { RemovalPlan.Item(leftover: $0, size: DiskSize.of($0.url)) }
        var draft = RemovalPlan(entries: [.init(app: app, items: items)])
        if choice == "app only" {
            draft.setAllFilesIncluded(false)
        } else if choice == "keep support" {
            let index = try #require(items.firstIndex { $0.leftover.category == "Application Support" })
            draft.entries[0].items[index].isIncluded = false
        }
        let review = draft
        let remover = Remover(policy: box.policy, trasher: FakeTrasher(in: box), runningBundles: { [] })

        #expect(review.stillMatches([app], finder: box.finder))
        let report = await remover.remove(review.requests) {
            review.canMoveFiles(afterRemovingApps: [], finder: box.finder)
        }
        let receipt = try #require(report.receipts.first)
        #expect(report.failed.isEmpty)
        #expect(receipt.items.count == 1 + review.includedCount)
        #expect(receipt.bytes == review.totalBytes)
        #expect(!FileManager.default.fileExists(atPath: bundle.path))
        #expect(FileManager.default.fileExists(atPath: cache.path) == (choice == "app only"))
        #expect(FileManager.default.fileExists(atPath: prefs.path) == (choice == "app only"))
        #expect(FileManager.default.fileExists(atPath: data.path) == (choice != "default"))
        #expect(FileManager.default.fileExists(atPath: unrelated.path))
        #expect(await remover.restore(receipt).isEmpty)
        #expect([bundle, cache, prefs, data, unrelated].allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    }
}
