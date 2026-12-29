import CullCore
import Foundation
import Testing
@testable import Cull

@Suite struct CLIQueryTests {
    @Test func commandGrammarKeepsTextAndJSONSeparate() throws {
        let list = try CLIRequest(["--json", "--list", "--search", "Example App", "--unused-days", "180",
                                   "--min-bytes", "5000000000", "--limit", "5", "--paths"])
        #expect(list.json && list.paths && !list.openReview)
        #expect(list.minBytes == 5_000_000_000 && list.unusedDays == 180 && list.limit == 5)
        #expect(list.search == "Example App")
        #expect(try CLIRequest(["--inspect", "--help", "--json"]).operation == .help)
        #expect(try CLIRequest(["--demo", "--list", "--json"]).demo)
        #expect(try CLIRequest(["--plan", "One", "Two Words"]).names == ["one", "two words"])
        #expect(try CLIRequest(["--inspect", "Local.app"]).path == "Local.app")
        #expect(try CLIRequest(["--security", "One", "--json"]).names == ["one"])
        let review = try CLIRequest(["--plan", "--path", "/Applications/One.app", "--open-review"])
        #expect(review.path == "/Applications/One.app" && review.openReview && !review.json && !review.demo)
    }

    @Test func badOptionsNeverFallThroughToAnUnfilteredScanOrAnAction() {
        for args in [
            [], ["--json"], ["--wipe"], ["--list", "extra"], ["--list", "--json", "--json"],
            ["--list", "--demo"], ["--demo", "--list", "--json", "--demo"], ["--security", "--paths"],
            ["--help", "One"], ["--version", "--demo", "--json"], ["--demo", "--version", "--json"],
            ["--inspect"], ["--inspect", "Local.app", "--json"], ["--inspect", "/One.app", "/Two.app"],
            ["--security", "--unused-days", "30"], ["--security", "X", "--path", "/X.app"],
            ["--list", "--needs-review"], ["--list", "--search", "\n"], ["--list", "--search", "--json"],
            ["--list", "--limit", "0"], ["--security", "--limit", "1", "--limit", "1"],
            ["--list", "--with-security"], ["--security", "--with-security", "--json"],
            ["--list", "--with-security", "--with-security", "--json"],
            ["--list", "--unused-days", "-1"], ["--list", "--unused-days", "0"],
            ["--list", "--min-bytes", "2e7"], ["--list", "--min-bytes", "9999999999999999999999"],
            ["--plan"], ["--plan", "One", "--json"], ["--plan", "--path", "X.app"],
            ["--plan", "--path", "/A.app", "--path", "/A.app"], ["--plan", "One", "--open-review"],
            ["--security", "--path", "/X.app", "--open-review"], ["--plan", "--path", "/X.app", "--open-review", "Y"],
            ["--plan", "--path", "/X.app", "--open-review", "--json"],
            ["--plan", "--path", "/X.app", "--open-review", "--demo", "--json"],
            ["--selftest", "--json"], ["--snapshot", "--json"], ["--nudge", "--json"]
        ] {
            do {
                _ = try CLIRequest(args)
                Issue.record("Unexpectedly allowed \(args)")
            } catch let problem as CLIProblem {
                #expect(problem.exitCode == 2)
            } catch { Issue.record(error) }
        }
    }

    @Test func demoDoesNotGuessCopiesOrFallBackToTheMac() async throws {
        let demo = CLISample.inventory()
        let unused = try await demo.list(CLIRequest(["--list", "--unused-days", "180", "--limit", "1", "--json"]))
        #expect(unused.matchedCount == 2 && unused.apps.map(\.name) == ["Studio Reel"])
        #expect(unused.apps.first?.usage.daysAgo == 215)
        let copies = try await demo.list(CLIRequest(["--list", "--search", "DRYDOCK", "--paths", "--json"]))
        let group = try #require(copies.apps.first)
        #expect(copies.matchedCount == 1 && group.sizeBytes == 3_670_000_000)
        #expect(group.usage.daysAgo == 5)
        #expect(group.copies.compactMap(\.version) == ["8.6", "4.2"])
        let old = try demo.resolve("/Applications/Archive/Drydock.app")
        let plan = try demo.plan(old, paths: true)
        #expect(plan.totalBytes == 1_370_000_000 && plan.files.isEmpty && plan.hasOtherCopies)
        #expect(throws: CLIProblem.invalidApp) { try demo.resolve("/System/Applications/TextEdit.app") }
    }

    @Test func privacyAndEvidenceApplyAcrossQueries() async throws {
        let demo = CLISample.inventory()
        let target = try demo.resolve("/Applications/Studio Reel.app")
        let inspection = demo.inspect(target, paths: false)
        let plan = try demo.plan(target, paths: false)
        let warnings = try await demo.security(CLIRequest(["--security", "--needs-review", "--json"]))
        #expect(inspection.totalBytes == 8_094_000_000 && plan.totalBytes == inspection.totalBytes)
        #expect(inspection.cacheBytes == 724_000_000 && inspection.otherBytes == 1_920_000_000)
        #expect(plan.files.count == 2 && plan.files.allSatisfy { $0.path == nil })
        #expect(inspection.app.path == nil && plan.app.path == nil && plan.app.usage == nil)
        #expect(inspection.security.signer?.team == "DEMO123456")
        #expect(inspection.security.previousSigner?.team == "DEMO456789")
        #expect(inspection.security.comparison == "changed" && inspection.security.needsReview)
        #expect(inspection.security.notarization == "confirmed")
        #expect(warnings.checkedCount == 6 && warnings.matchedCount == 2 && !warnings.incomplete)
        #expect(warnings.apps.map(\.app.name) == ["Studio Reel", "Draft Table"])
        #expect(warnings.apps.last?.app.eligibility == .kept)
        #expect(warnings.apps.allSatisfy { $0.app.path == nil && $0.app.usage == nil && $0.app.sizeBytes == nil })
        let kept = try demo.plan(demo.resolve("/Applications/Draft Table.app"), paths: true)
        let running = try demo.plan(demo.resolve("/Applications/Fathom Browser.app"), paths: true)
        #expect(kept.app.eligibility == .kept && kept.totalBytes == 0 && kept.files.isEmpty)
        #expect(running.app.eligibility == .running && running.totalBytes == 0 && running.files.isEmpty)
    }

    @Test func missingSigningHistoryIsDifferentFromACheckThatFailed() {
        let team = SigningIdentity(team: "DEMO123456", name: "Test Co")
        let first = TrustCheck(.developerID, signer: team)
        #expect(SignatureReport(first, historyAvailable: true).comparison == "noHistory")
        #expect(SignatureReport(first, historyAvailable: false).comparison == "historyUnavailable")
        #expect(SignatureReport(first, historyAvailable: true).notarization == "unconfirmedOffline")
        let renewal = TrustCheck(.developerID, signer: team, previous: team)
        #expect(SignatureReport(renewal, historyAvailable: true).comparison == "unchanged")
        let broken = SignatureReport(TrustCheck(.invalid, signer: team, previous: team), historyAvailable: true)
        #expect(broken.signer == nil && broken.comparison == "unverified" && broken.needsReview)
    }

    @Test func combinedQueryChecksOnlyDisplayedCopiesAndReportsFailures() async throws {
        let fixture = AppFixture()
        defer { fixture.cleanUp() }
        let editor = try fixture.make("Editor", id: "test.editor").withSize(0, source: .pending)
        let archive = try fixture.make("Archive", id: "test.editor").withSize(0, source: .pending)
        let other = try fixture.make("Player", id: "test.other").withSize(1)
        let recent = try fixture.make("New", id: "test.new", usage: .opened(.now)).withSize(999_999)
        let input = CLIInventory(apps: [editor, archive, other, recent], kept: KeptApps(), policy: fixture.policy,
                                 screenTime: .off, history: SigningHistory())
        let request = try CLIRequest(["--list", "--unused-days", "180", "--with-security", "--limit", "1", "--json"])
        let result = await input.list(request) { url, _ in
            #expect(url == editor.id || url == archive.id)
            return TrustCheck(url == editor.id ? .unsigned : .unavailable)
        }
        let first = try #require(result.apps.first)
        #expect(result.apps.count == 1 && result.matchedCount == 2)
        #expect(result.checkedCount == 2 && result.incomplete == true && result.historyAvailable == true)
        #expect(first.sizeBytes == DiskSize.of(editor.id) + DiskSize.of(archive.id))
        #expect(Set(first.copies.compactMap(\.security?.signature)) == ["unsigned", "unavailable"])
        #expect(first.copies.allSatisfy { $0.path == nil })
        let only = try await input.list(CLIRequest(["--list", "--search", "Archive", "--min-bytes", "1", "--json"])) { _, _ in
            Issue.record("Plain listings should not run signature checks")
            return TrustCheck(.unsigned)
        }
        #expect(only.apps.first?.sizeBytes == first.sizeBytes)
        #expect(only.checkedCount == nil && only.incomplete == nil)
        #expect(only.apps.first?.copies.allSatisfy { $0.security == nil } == true)
        let plan = try input.plan(AppInspection(editor, listed: true), paths: false)
        #expect(plan.app.sizeBytes == DiskSize.of(editor.id) && plan.totalBytes == plan.app.sizeBytes)
    }

    @Test func failuresStayVisibleWhenLimitingResultsAndHistoryIsReadOnly() async throws {
        let fixture = AppFixture()
        defer { fixture.cleanUp() }
        let old = try fixture.make("Old", id: "test.example.old")
        let other = try fixture.make("Other", id: "test.example.other")
        let team = SigningIdentity(team: "DEMO123456", name: "Example")
        let file = fixture.root.appending(path: "signers.json")
        var history = SigningHistory()
        history.record([old.id: TrustCheck(.developerID, signer: team)])
        try history.save(to: file)
        let original = try Data(contentsOf: file)
        let inventory = CLIInventory(apps: [old, other], kept: KeptApps(), policy: fixture.policy,
                                     screenTime: .off, history: try SigningHistory.load(from: file))
        let request = try CLIRequest(["--security", "--needs-review", "--limit", "1", "--json"])
        let report = try await inventory.security(request) { url, previous in
            if url == old.id {
                return TrustCheck(.developerID, signer: SigningIdentity(team: "SAMPLE0002", name: "New"),
                                  previous: previous)
            }
            return TrustCheck(.unavailable, error: "Private disk error in \(url.path)")
        }
        #expect(report.incomplete && report.checkedCount == 2 && report.matchedCount == 2)
        #expect(report.unavailableCount == 1 && report.apps.count == 1)
        #expect(report.apps.first?.security.comparison == "changed")
        #expect(try Data(contentsOf: file) == original)
        let missing = CLIInventory(apps: [other], kept: KeptApps(), policy: fixture.policy, screenTime: .off, history: nil)
        let partial = try await missing.security(request) { _, _ in TrustCheck(.apple, signer: team) }
        #expect(partial.incomplete && !partial.historyAvailable && partial.checkedCount == 1 && partial.apps.isEmpty)
    }

    @MainActor @Test func suggestionsMatchTheWindowAndUseEvidenceConservatively() async throws {
        let fixture = AppFixture()
        defer { fixture.cleanUp() }
        let old = try fixture.make("Old", id: "test.example.old")
        let missing = try fixture.make("Unknown", id: "test.example.missing", usage: .never)
        let here = try fixture.make("Here", id: "test.example.here", usage: .activity(.distantPast))
        let recent = try fixture.make("Recent", id: "test.example.old", usage: .opened(.now), seconds: 60)
        let kept = try fixture.make("Keep", id: "test.example.kept")
        let outside = try fixture.make("Other", id: "test.example.here", folder: fixture.root)
        let installed = AppInfo(url: fixture.apps.appending(path: "Estimate.app"), name: "Estimate",
                                bundleID: "test.example.estimate", size: 4096, usage: .never, installed: .distantPast)
        let model = fixture.model([old, missing, here, recent, kept, outside, installed])
        model.setKept(true, for: kept)
        let inventory = CLIInventory(apps: model.apps, kept: model.keptApps, policy: model.policy,
                                     screenTime: .noAccess, history: nil)
        let list = try await inventory.list(CLIRequest(["--list", "--unused-days", "180", "--json"]))
        #expect(list.apps.map(\.name) == model.visible.map(\.name))
        #expect(list.apps.map(\.sizeBytes) == [4096, 2048])
        #expect(list.apps.map(\.usage.basis) == ["installationEstimate", "fileActivity"])
        #expect(list.screenTime == "noAccess")
        #expect(UsageReport(missing, now: .now).daysAgo == nil)
        #expect(UsageReport(recent, now: .now).basis == "openRecordOrScreenTime")
        let result = try await inventory.list(CLIRequest(["--list", "--search", "Unknown", "--json"]))
        #expect(result.apps.first?.usage.basis == "unknown")
        let blocked = try inventory.plan(inventory.resolve(outside.url.path), paths: true)
        #expect(blocked.app.eligibility == .outsideApplications && blocked.totalBytes == 0)
    }

    @MainActor @Test func exactPlanMatchesReviewAndLeavesSharedFilesAndDownloadsAlone() async throws {
        let fixture = AppFixture()
        defer { fixture.cleanUp() }
        let app = try fixture.make("Camera", id: "test.example.camera")
        let other = try fixture.make("Other", id: "test.example.other")
        let download = try fixture.make("Camera", id: "test.example.camera", folder: fixture.root)
        let cache = fixture.library.appending(path: "Caches/test.example.camera")
        let data = fixture.library.appending(path: "Application Support/Camera")
        for url in [cache, data] {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data(repeating: 1, count: 8192).write(to: url.appending(path: "data"))
        }
        let model = fixture.model([app, other])
        let inventory = CLIInventory(apps: model.apps, kept: KeptApps(), policy: model.policy,
                                     screenTime: .off, history: nil)
        let target = try inventory.resolve(app.url.path)
        let plan = try inventory.plan(target, paths: true)
        model.toggleCopy(other)
        await model.review(only: target)
        #expect(plan.totalBytes == model.plan?.totalBytes)
        #expect(Set(plan.files.compactMap(\.path)) == [cache.path, data.path])
        #expect(plan.totalBytes == app.size + DiskSize.of(cache) + DiskSize.of(data))
        #expect(try inventory.plan(target, paths: false).files.allSatisfy { $0.path == nil })
        let unlisted = try inventory.resolve(download.url.path)
        #expect(throws: CLIProblem.notListed) { try inventory.plan(unlisted, paths: false) }
        let copy = try fixture.make("Second", id: "test.example.CAMERA")
        let multiple = CLIInventory(apps: [app, other, copy], kept: KeptApps(), policy: model.policy,
                                    screenTime: .off, history: nil)
        let shared = try multiple.plan(target, paths: true)
        #expect(shared.hasOtherCopies && shared.totalBytes == app.size && shared.files.isEmpty)
        #expect(model.selection == [other.id])
        #expect(FileManager.default.fileExists(atPath: cache.path))
    }
}
