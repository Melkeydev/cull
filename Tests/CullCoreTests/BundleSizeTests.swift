import Foundation
import Testing
@testable import CullCore

@Suite struct BundleSizeTests {
    private func pending(in box: Sandbox, name: String = "Sample", id: String = "org.example.sample") throws -> AppInfo {
        let url = try box.makeApp("\(name).app", bundleID: id)
        return AppInfo(url: url, name: name, bundleID: id, version: "1.2").withSize(0, source: .pending)
    }

    @Test func discoveryKeepsEveryCopyAndTheSameEvidence() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.makeApp("Sample.app", bundleID: "org.example.one")
        try box.makeApp("Archive/Copy.app", bundleID: "org.example.one")
        try box.makeApp("Player.app", bundleID: "org.example.player")
        try box.touch("Legacy.app/Contents/Resources/Data", in: box.apps)
        try FileManager.default.createDirectory(at: box.apps.appending(path: "Empty.app"), withIntermediateDirectories: true)
        var scanner = AppScanner(roots: [box.apps], userLibrary: box.userLibrary)
        let now = Date.now
        scanner.history = ["org.example.one": RecentUse(lastUsed: now.addingTimeInterval(-20), seconds: 301)]
        let first = scanner.discover(now: now)
        let eager = scanner.scan(now: now)
        #expect(Set(first.map(\.name)) == ["Sample", "Copy", "Player", "Legacy"])
        #expect(first.filter { $0.recentUse == 301 }.count == 2)
        var sizes = BundleSizes()
        let measured = try #require(await sizes.finish(first))
        #expect(Set(measured) == Set(eager))
    }

    @Test func sizeStatusCombinesOnlyTheCopiesThatCount() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let first = try pending(in: box)
        let second = try pending(in: box, name: "Older").withSize(4096)
        let group = AppInventory([first, second])
        #expect(group.apps.count == 1)
        #expect(group.apps[0].isSizePending && !group.apps[0].hasSize)
        let one = try #require(group.suggestions(eligible: [second.id]).first)
        #expect(one.size == second.size && one.hasSize)
        #expect(!first.matchesMetadata(of: second))
        #expect(first.matchesMetadata(of: first.withSize(2048)))
    }

    @Test func cacheIsPerCopyAndDropsChangedExpiredRemovedAndIndexedApps() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = try pending(in: box)
        let other = try pending(in: box, name: "Second")
        var sizes = BundleSizes()
        let initial = try #require(await sizes.finish([app, other], measure: { $0 == app.id ? 123 : 456 }))
        #expect(initial.map(\.size) == [123, 456])
        var expired = sizes
        #expect(expired.reuse(in: [app], now: .now + .seconds(121)) == [app])
        var removed = sizes
        _ = removed.reuse(in: [])
        #expect(removed.reuse(in: [other]) == [other])
        var indexed = sizes
        #expect(indexed.reuse(in: [app.withSize(400)]) == [app.withSize(400)])
        #expect(indexed.reuse(in: [app]) == [app])
        let reordered = sizes.reuse(in: [other, app])
        #expect(reordered.map(\.size) == [456, 123])
        #expect(reordered.allSatisfy { $0.sizeState == .cached })
        let cached = await sizes.finish(reordered, measure: { _ in
            Issue.record("A valid cached size should avoid the walk")
            return nil
        })
        #expect(cached == reordered)
        try box.touch("Contents/added", in: other.id)
        let changed = sizes.reuse(in: [app, other])
        #expect(changed[0].size == 123 && changed[1].isSizePending)
        try FileManager.default.moveItem(at: app.url, to: box.root.appending(path: "Before.app"))
        let replacement = try pending(in: box)
        #expect(sizes.reuse(in: [replacement]) == [replacement])
    }

    @Test func neverReuseAFailedWalkOrAnEditDuringMeasurement() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = try pending(in: box)
        var sizes = BundleSizes()
        let failed = try #require(await sizes.finish([app], measure: { _ in nil }))
        #expect(!failed[0].hasSize && !failed[0].isSizePending)
        #expect(sizes.reuse(in: [app]) == [app])
        _ = await sizes.finish([app], measure: { url in
            try? Data("changed".utf8).write(to: url.appending(path: "Contents/Data"))
            return 8192
        })
        #expect(sizes.reuse(in: [app]) == [app])
        #expect(DiskSize.walk(box.apps.appending(path: "Missing.app"), cancellable: true) == nil)
    }

    @Test func cancelledWorkDoesNotPublishAPartialTotal() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = try pending(in: box)
        let task = Task {
            var sizes = BundleSizes()
            withUnsafeCurrentTask { $0?.cancel() }
            #expect(DiskSize.walk(app.url, cancellable: true) == nil)
            return await sizes.finish([app], measure: { _ in
                Issue.record("A cancelled scan must not schedule a walk")
                return 1
            })
        }
        #expect(await task.value == nil)
    }

    @Test func reviewAndInspectionMeasureWhenADisplaySizeIsPendingOrCached() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = try pending(in: box)
        let payload = try box.touch("Contents/Resources/Folder/asset", in: app.id)
        var sizes = BundleSizes()
        _ = await sizes.finish([app])
        // Writing inside the bundle need not change the outer directory stamp.
        try Data(repeating: 3, count: 500_000).write(to: payload)
        let current = DiskSize.of(app.url)
        let prior = sizes.reuse(in: [app])[0]
        #expect(prior.sizeState == .cached && prior.size != current)
        for target in [app, prior] {
            let inspection = AppInspection(target, listed: true)
            #expect(inspection.sizes(in: [target], finder: box.finder).bundle == current)
            let plan = RemovalPlan.review([target], installed: [target], policy: box.policy)
            #expect(plan.totalBytes == current)
            #expect(plan.stillMatches([app], finder: box.finder))
        }
    }
}
