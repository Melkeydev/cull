import Foundation
import Testing
@testable import CullCore

@Suite struct ReviewChangesTests {
    private let id = "org.example.editor"

    private func review(in box: Sandbox) throws -> RemovalPlan {
        let app = try box.makeApp("Editor.app", bundleID: id)
        let editor = AppInfo(url: app, name: "Editor", bundleID: id, version: "1.2")
        try box.touch("Caches/\(id)/local", in: box.userLibrary)
        let found = try #require(box.finder.find(for: [editor], installed: [editor])[app])
        #expect(found.count == 1)
        let items = found.map { RemovalPlan.Item(leftover: $0, size: DiskSize.of($0.url)) }
        return RemovalPlan(entries: [.init(app: editor, items: items)])
    }

    private func scan(_ box: Sandbox) -> [AppInfo] {
        AppScanner(roots: [box.apps], userLibrary: box.userLibrary).scan()
    }

    @Test func aNewCopyProtectsTheDataButNeverAddsToTheReview() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        var plan = try review(in: box)
        plan.setUserCachesIncluded(true)
        #expect(plan.stillMatches(scan(box), finder: box.finder))
        try box.touch("Preferences/\(id).plist", in: box.userLibrary)
        #expect(plan.stillMatches(scan(box), finder: box.finder))
        #expect(plan.requests.first?.leftovers.count == 1)

        try box.makeApp("Copy.app", bundleID: id)
        #expect(!plan.stillMatches(scan(box), finder: box.finder))
        plan.keepAllFiles()
        #expect(plan.stillMatches(scan(box), finder: box.finder))
    }

    @Test func anAppReplacedByTheSameVersionNeedsAnotherReview() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let plan = try review(in: box)
        let app = try #require(plan.entries.first?.id)
        try FileManager.default.moveItem(at: app, to: box.root.appending(path: "Moved.app"))
        #expect(!plan.stillMatches(scan(box), finder: box.finder))
        try box.makeApp("Editor.app", bundleID: id)
        #expect(!plan.stillMatches(scan(box), finder: box.finder))
    }

    @Test func aReplacedCacheOnlyVetoesAReviewIncludingIt() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        var plan = try review(in: box)
        let folder = try #require(plan.entries.first?.items.first?.id)
        try FileManager.default.moveItem(at: folder, to: box.root.appending(path: "Moved"))
        try box.touch("Caches/\(id)/new", in: box.userLibrary)
        #expect(plan.stillMatches(scan(box), finder: box.finder))
        plan.setUserCachesIncluded(true)
        #expect(!plan.stillMatches(scan(box), finder: box.finder))
    }

    @Test func aNewVersionOrRunningAppStopsTheMove() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let plan = try review(in: box)
        let app = try #require(plan.entries.first?.id)
        let new = AppInfo(url: app, name: "Editor", bundleID: id, version: "1.3")
        let running = AppInfo(url: app, name: "Editor", bundleID: id, version: "1.2", usage: .running)
        #expect(!plan.stillMatches([new], finder: box.finder))
        #expect(!plan.stillMatches([running], finder: box.finder))
    }

    @Test func anInPlaceUpdateWithAnOldInventoryStopsTheReview() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let plan = try review(in: box)
        let before = scan(box)
        #expect(plan.stillMatches(before, finder: box.finder))
        let file = try #require(before.first?.url.appending(path: "Contents/Info.plist"))
        let changed = ["CFBundleIdentifier": id, "CFBundleShortVersionString": "2.0"]
        try PropertyListEncoder().encode(changed).write(to: file)
        #expect(!plan.stillMatches(before, finder: box.finder))
        try Data("damaged".utf8).write(to: file)
        #expect(!plan.stillMatches(before, finder: box.finder))
    }

    @Test(arguments: ["new copy", "reinstalled", "replaced cache", "unchanged"])
    func recheckFilesAfterFinderMovesAnApp(change: String) async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        var draft = try review(in: box)
        draft.setUserCachesIncluded(true)
        let plan = draft
        let cache = try #require(plan.requests.first?.leftovers.first)
        let app = try #require(plan.requests.first?.app)
        let remover = Remover(policy: box.policy, trasher: FakeTrasher(in: box), runningBundles: { [] })
        #expect(plan.stillMatches(scan(box), finder: box.finder))
        let report = await remover.remove(plan.requests) {
            do {
                #expect(!FileManager.default.fileExists(atPath: app.path))
                switch change {
                case "new copy": try box.makeApp("Second.app", bundleID: id)
                case "reinstalled": try box.makeApp("Editor.app", bundleID: id)
                case "replaced cache":
                    try FileManager.default.moveItem(at: cache, to: box.root.appending(path: "Previous cache"))
                    try box.touch("Caches/\(id)/new", in: box.userLibrary)
                default: break
                }
            } catch {
                Issue.record("Couldn’t make the fixture \(error)")
                return false
            }
            return plan.canMoveFiles(afterRemovingApps: scan(box), finder: box.finder)
        }
        let kept = change != "unchanged"
        #expect(report.removed == (kept ? [app] : [app, cache]))
        #expect(report.receipts.first?.items.map(\.original) == report.removed)
        #expect((report.failed[cache] != nil) == kept)
        #expect(FileManager.default.fileExists(atPath: cache.path) == kept)
    }
}
