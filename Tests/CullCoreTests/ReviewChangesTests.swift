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
}
