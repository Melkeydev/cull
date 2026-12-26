import CullCore
import Foundation
import Testing
@testable import Cull

@MainActor @Suite struct InspectionWorkflowTests {
    /// A private copy of Applications and Library. This model has no preferences or removal store.
    private struct Fixture {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString).resolvingSymlinksInPath()
        var apps: URL { root.appending(path: "Applications") }
        var library: URL { root.appending(path: "Library") }
        @MainActor func model(_ apps: [AppInfo]) -> AppModel {
            let policy = RemovalPolicy(appRoots: [self.apps], userLibrary: library,
                                       systemLibrary: root.appending(path: "System"), userTrash: root.appending(path: ".Trash"))
            let model = AppModel(receiptStore: nil, preferences: nil, policy: policy)
            model.stage(apps)
            return model
        }

        func make(_ name: String, id: String, usage: Usage = .opened(.distantPast),
                  seconds: Double? = nil, folder: URL? = nil) throws -> AppInfo {
            let url = (folder ?? apps).appending(path: name + ".app", directoryHint: .isDirectory)
            let contents = url.appending(path: "Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            try PropertyListEncoder().encode(["CFBundleIdentifier": id]).write(to: contents.appending(path: "Info.plist"))
            return AppInfo(url: url, name: name, bundleID: id, size: 2048, usage: usage, recentUse: seconds)
        }

        func cleanUp() { try? FileManager.default.removeItem(at: root) }
    }

    @Test func searchIncludesRecentAndIneligibleAppsWithoutSelectingThem() throws {
        let fixture = Fixture()
        defer { fixture.cleanUp() }
        let app = try fixture.make("Old", id: "test.example.old")
        let trial = try fixture.make("Trial", id: "test.example.trial", usage: .opened(.now))
        let live = try fixture.make("Working", id: "test.example.active", usage: .running)
        let elsewhere = try fixture.make("Other", id: "test.example.other", folder: fixture.root)
        let model = fixture.model([app, trial, live, elsewhere])
        #expect(model.visible == [app])
        model.toggle(app)
        model.search = "TRIAL"
        #expect(model.timelineApps == [trial])
        #expect(model.hiddenCount == 1)
        model.toggleAll()
        #expect(model.selected == [app, trial])
        model.search = "test.example"
        #expect(model.visible.count == 4)
        #expect(model.allSelected)
        model.toggleCopy(live)
        model.toggleCopy(elsewhere)
        #expect(model.selection == [app.id, trial.id])
        model.search = ""
        #expect(model.filter == .halfYear)
        #expect(model.visible == [app])
        #expect(model.hiddenCount == 1)
    }

    @Test func inspectionReviewsOnlyTheExactCopyAndPreservesOtherSelections() async throws {
        let fixture = Fixture()
        defer { fixture.cleanUp() }
        let editor = try fixture.make("Editor", id: "test.example.editor")
        let second = try fixture.make("Second", id: "test.example.editor")
        let other = try fixture.make("Other", id: "test.example.other")
        let file = fixture.library.appending(path: "Caches/test.example.editor")
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        let model = fixture.model([editor, second, other])
        model.toggle(other)
        model.mode = .security
        await model.inspect([second.id])?.value
        let target = try #require(model.inspection)
        #expect(target.id == second.id)
        #expect(!model.canInspect)
        #expect(model.plan == nil)
        #expect(model.selection == [other.id])
        model.inspection = nil
        await model.review(only: target)
        #expect(model.plan?.requests.map(\.app) == [second.url])
        #expect(model.plan?.entries.first?.items.isEmpty == true)
        #expect(model.plan?.totalBytes == second.size)
        #expect(model.selection == [other.id])
        model.plan = nil
        model.setKept(true, for: editor)
        await model.review(only: target)
        #expect(model.plan == nil)
        #expect(model.selected == [other])
        #expect(model.timelineApps.count == 2)
    }

    @Test func sharedCacheIsIncludedOnceOnlyWhenAllCopiesAreSelected() async throws {
        let fixture = Fixture()
        defer { fixture.cleanUp() }
        let id = "test.example.editor"
        let first = try fixture.make("Editor", id: id)
        let second = try fixture.make("Editor Copy", id: id)
        let cache = fixture.library.appending(path: "Caches/\(id)")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try Data("shared".utf8).write(to: cache.appending(path: "data"))
        let model = fixture.model([first, second])
        model.toggleCopy(first)
        await model.review()
        #expect(model.plan?.includedCount == 0)

        model.plan = nil
        model.toggleCopy(second)
        await model.review()
        let plan = try #require(model.plan)
        #expect(plan.requests.flatMap(\.leftovers).map(\.path) == [cache.path])
        #expect(plan.totalBytes == first.size + second.size + DiskSize.of(cache))
    }

    @Test func droppedDownloadCanNeverBorrowAnInstalledAppsReview() async throws {
        let fixture = Fixture()
        defer { fixture.cleanUp() }
        let a = try fixture.make("Trial", id: "test.example.trial")
        let download = try fixture.make("Trial", id: "test.example.trial", folder: fixture.root)
        let model = fixture.model([a])
        model.toggle(a)
        await model.inspect([download.url])?.value
        let target = try #require(model.inspection)
        #expect(!target.listed)
        model.inspection = nil
        await model.review(only: target)
        #expect(model.plan == nil)
        #expect(model.selection == [a.id])
        await model.inspect([a.url, download.url])?.value
        #expect(model.inspectionProblem != nil)
        #expect(!model.isInspecting)
    }

    @Test func bothCopiesShowSharedUsageAndTheGroupHasOneSecurityWarning() throws {
        let fixture = Fixture()
        defer { fixture.cleanUp() }
        let a = try fixture.make("Editor", id: "test.example.editor", usage: .opened(.now), seconds: 80)
        let b = try fixture.make("Second", id: "test.example.EDITOR", usage: .opened(.now), seconds: 80)
        let model = fixture.model([a, b])
        #expect(model.sharedActivity(for: a)?.contains("across these copies") == true)
        #expect(model.sharedActivity(for: b)?.contains("across these copies") == true)
        model.checks[a.id] = TrustCheck(.apple)
        model.checks[b.id] = TrustCheck(.invalid)
        model.setKept(true, for: b)
        #expect(model.reviewCount == 1)
        model.apps = [b]
        #expect(model.sharedActivity(for: b) == nil)
    }

    @Test func anInspectedCopyCanProtectTheWholeGroupAndUndoKeep() async throws {
        let fixture = Fixture()
        defer { fixture.cleanUp() }
        let first = try fixture.make("Studio", id: "test.example.studio")
        let second = try fixture.make("Studio Trial", id: "test.example.studio")
        let model = fixture.model([first, second])
        let group = try #require(model.visible.first)
        model.toggle(group)
        model.toggleCopy(first)
        #expect(!model.canScan && !model.canInspect)
        model.inspectingCopies = nil
        await model.inspect([second.url])?.value
        let copy = try #require(model.inspection?.app)
        #expect(copy.id == second.id)
        #expect(model.hasOtherCopies(of: copy))
        model.setKept(true, for: copy)
        #expect(model.isKept(first) && model.selection.isEmpty)
        #expect(model.visible.isEmpty)
        model.setKept(false, for: copy)
        #expect(model.visible == [group] && model.selected.isEmpty)
        #expect(model.plan == nil)
        model.inspection = nil
        #expect(model.canInspect)
    }

    @Test func securitySearchFindsTheSignerOfAnyCopyAndKeepsWarningsVisible() throws {
        let fixture = Fixture()
        defer { fixture.cleanUp() }
        let a = try fixture.make("Studio", id: "test.example.studio")
        let b = try fixture.make("Archive", id: "test.example.studio")
        let c = try fixture.make("Test", id: "test.example.other")
        let model = fixture.model([a, b, c])
        model.mode = .security
        model.checks[a.id] = TrustCheck(.invalid)
        model.checks[b.id] = TrustCheck(.developerID, signer: SigningIdentity(team: "DEMO123456", name: "Café Software"))
        let group = try #require(model.inventory.apps.first)
        for query in ["studio", "Archive", "test.example.studio", "cafe", " demo123456 "] {
            #expect(model.securityResults(matching: query) == [group])
        }
        #expect(model.securityResults(matching: "missing").isEmpty)
        #expect(model.securityResults(matching: "  ") == [group, c])
        #expect(model.timelineApps == [group, c])
        #expect(model.reviewCount == 1 && model.trust(for: group)?.signature == .invalid)
    }

    @Test func aReviewIncludesMatchedFilesAndBlocksASecondReview() async throws {
        let fixture = Fixture()
        defer { fixture.cleanUp() }
        let a = try fixture.make("Player", id: "test.example.player")
        let b = try fixture.make("Editor", id: "test.example.editor")
        let cache = fixture.library.appending(path: "Caches/test.example.player")
        let support = fixture.library.appending(path: "Application Support/Player")
        for file in [cache, support] {
            try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
            try Data("test".utf8).write(to: file.appending(path: "data"))
        }
        let model = fixture.model([a, b])
        model.toggle(a)
        await model.review()
        let plan = try #require(model.plan)
        #expect(plan.includedCount == 2)
        #expect(Set(plan.requests.flatMap(\.leftovers).map(\.path)) == [cache.path, support.path])
        #expect(plan.totalBytes == a.size + DiskSize.of(cache) + DiskSize.of(support))
        #expect(!model.canInspect && !model.canScan)
        await model.review(only: AppInspection(b, listed: true))
        #expect(model.plan?.id == plan.id)
        model.plan = nil
        await model.review(only: AppInspection(a, listed: true))
        #expect(model.plan?.requests.first?.leftovers == plan.requests.first?.leftovers)
        #expect(model.plan?.totalBytes == plan.totalBytes)
        model.setKept(true, for: a)
        #expect(model.plan == nil)
        #expect(model.canScan)
    }
}
