import Foundation
import Testing
@testable import CullCore

@Suite struct SigningAlertsTests {
    let team = SigningIdentity(team: "STUDIO1234", name: "First Studio")
    let replacement = SigningIdentity(team: "OTHER12345", name: "Second Studio")
    let app = URL(filePath: "/Applications/Private.app")
    let copy = URL(filePath: "/Applications/Archive/Private.app")

    @Test func scheduledScanCoversInstalledCopiesOnlyWithoutUsageOrSizes() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let first = try box.makeApp("First.app", bundleID: "test.app")
        let copy = try box.makeApp("Other/Copy.app", bundleID: "test.app")
        try box.makeApp("Cull.app", bundleID: CullBuild.release.rawValue)
        try box.makeApp("Preview.app", bundleID: CullBuild.preview.rawValue)
        try box.makeApp("Other/Helper.app", bundleID: "test.helper", isBackgroundOnly: true)
        try box.makeApp("First.app/Contents/Helper.app", bundleID: "test.nested")
        try box.touch("Caches/test.app/data", in: box.userLibrary)
        try FileManager.default.createSymbolicLink(at: box.apps.appending(path: "Link.app"), withDestinationURL: first)
        let apps = AppScanner.signingTargets(in: [box.apps])
        #expect(Set(apps.map(\.url)) == [first, copy])
        #expect(apps.allSatisfy { $0.usage == .never && $0.size == 0 && $0.recentUse == nil })
    }

    @Test func dailyJobIsIndependentAndDoesNotRunAtLogin() throws {
        let job = NotificationJob.signingAlerts
        let binary = "/Applications/Cull.app/Contents/MacOS/Cull"
        let data = try job.plist(executable: binary)
        let plist = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(plist["Label"] as? String == "dev.melkey.Cull.signing-alerts")
        #expect(plist["ProgramArguments"] as? [String] == [binary, "--check-signers"])
        #expect(plist["StartCalendarInterval"] as? [String: Int] == ["Hour": 11, "Minute": 0])
        #expect(plist["ProcessType"] as? String == "Background")
        #expect(plist["KeepAlive"] == nil && plist["RunAtLoad"] == nil)
        #expect(job.plistURL != NudgeAgent.plistURL)
        #expect(job.executable(in: data) == binary)
        #expect(try job.executable(in: NudgeAgent.plist(executable: binary)) == nil)
        #expect(try job.executable(in: job.plist(executable: "/usr/bin/true")) == nil)
        #expect(job.executable(in: Data("corrupt".utf8)) == nil)
        for extra in [["RunAtLoad": true], ["KeepAlive": true]] {
            let custom = plist.merging(extra) { _, other in other }
            let data = try PropertyListSerialization.data(fromPropertyList: custom, format: .xml, options: 0)
            #expect(job.executable(in: data) == nil)
        }
        var custom = plist
        custom["StartCalendarInterval"] = ["Minute": 5]
        let altered = try PropertyListSerialization.data(fromPropertyList: custom, format: .xml, options: 0)
        #expect(job.executable(in: altered) == nil)
    }

    @Test func noWarningForFirstSightingsRenewalsOrFailedValidation() {
        let renewal = SigningIdentity(team: team.team, name: "New Name")
        for check in [
            TrustCheck(.developerID, signer: team), TrustCheck(.unsigned),
            TrustCheck(.appStore, signer: renewal, previous: team),
            TrustCheck(.invalid, previous: team), TrustCheck(.unavailable, previous: team),
            TrustCheck(.adHoc, previous: team), TrustCheck(.unverified, previous: team),
            TrustCheck(.developerID, signer: replacement, previous: team, error: "failed")
        ] {
            #expect(SigningAlerts.changes([app: check], notified: [:]).notice == nil)
        }
        let unsigned = TrustCheck(.unsigned, previous: team)
        #expect(unsigned.becameUnsigned && unsigned.label == "Now unsigned")
        #expect(unsigned.reviewPriority == TrustCheck(.invalid).reviewPriority)
    }

    @Test func onePrivateAlertForMultipleCopiesWithNoRepeatsUntilSomethingChanges() throws {
        let changed = TrustCheck(.developerID, signer: replacement, previous: team)
        let removed = TrustCheck(.unsigned, previous: team)
        let checks = [app: changed, copy: removed]
        let first = SigningAlerts.changes(checks, notified: [:])
        let message = try #require(first.notice)
        #expect(message == SigningNotice(changed: 1, unsigned: 1))
        #expect(!message.title.contains("Private") && !message.body.contains("Studio"))
        #expect(first.next.count == 2)
        #expect(!String(describing: first.next).contains("Applications"))
        #expect(SigningAlerts.changes(checks, notified: first.next).notice == nil)
        let failed = SigningAlerts.changes([app: .init(.unavailable, previous: team), copy: removed], notified: first.next)
        #expect(failed.next == first.next && failed.notice == nil)
        let loss = SigningAlerts.changes([app: removed, copy: removed], notified: first.next)
        #expect(loss.notice == SigningNotice(unsigned: 1))
        let resolved = SigningAlerts.changes([app: .init(.developerID, signer: team, previous: team), copy: removed],
                                             notified: first.next)
        #expect(resolved.notice == nil && resolved.next.count == 1)
        #expect(SigningAlerts.changes(checks, notified: resolved.next).notice == SigningNotice(changed: 1))
    }

    @Test func aDailyCheckBuildsHistoryAndNeverApprovesAChange() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let file = box.root.appending(path: "Cull/signers.json")
        let path = try box.makeApp("Studio.app", bundleID: "test.studio")
        let apps = [AppInfo(url: path, name: "Studio", bundleID: "test.studio", version: "1.2")]
        let initial = try await SigningAlerts.run(apps: apps, historyFile: file, notified: [:],
                                                 enabled: { true }, inspect: { _, prior in
            TrustCheck(.developerID, signer: team, previous: prior)
        }) { _ in Issue.record("A baseline never needs a notification") }
        #expect(initial.isEmpty)
        #expect(try SigningHistory.load(from: file)[path] == team)
        let changed: @Sendable (URL, SigningIdentity?) -> TrustCheck = { _, prior in
            TrustCheck(.developerID, signer: replacement, previous: prior)
        }
        await #expect(throws: CocoaError.self) {
            try await SigningAlerts.run(apps: apps, historyFile: file, notified: initial,
                                        enabled: { true }, inspect: changed) { _ in throw CocoaError(.fileWriteUnknown) }
        }
        let delivered = try await SigningAlerts.run(apps: apps, historyFile: file, notified: initial,
                                                   enabled: { true }, inspect: changed) { notice in
            #expect(notice.changed == 1 && notice.unsigned == 0)
        }
        #expect(delivered.count == 1)
        let repeatCheck = try await SigningAlerts.run(apps: apps, historyFile: file, notified: delivered,
                                                     enabled: { true }, inspect: changed) { _ in
            Issue.record("Repeated a delivered change")
        }
        #expect(repeatCheck == delivered)
        #expect(try SigningHistory.load(from: file)[path] == team)
    }

    @Test func disabledCancelledAndCorruptRunsDoNotWrite() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let file = box.root.appending(path: "signers.json")
        let apps = [box.app("Private", id: "test.example")]
        let original = ["location": "event"]
        let run: @Sendable (Bool) async throws -> [String: String] = { enabled in
            try await SigningAlerts.run(apps: apps, historyFile: file, notified: original, enabled: { enabled },
                                        inspect: { _, _ in
                Issue.record("Should not inspect anything")
                return TrustCheck(.unsigned)
            }) { _ in Issue.record("No notification is allowed") }
        }
        #expect(try await run(false) == original)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await run(true)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!FileManager.default.fileExists(atPath: file.path))
        let corrupt = Data("not JSON".utf8)
        try corrupt.write(to: file)
        await #expect(throws: DecodingError.self) { try await run(true) }
        #expect(try Data(contentsOf: file) == corrupt)
    }

    @Test func aTeamRememberedInTheWindowDuringTheScanWins() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = box.app("Example", id: "test.example")
        let file = box.root.appending(path: "signers.json")
        var history = SigningHistory()
        history.record([app.id: TrustCheck(.developerID, signer: team)])
        try history.save(to: file)
        let newTeam = replacement
        await #expect(throws: SigningHistory.Conflict.history) {
            try await SigningAlerts.run(apps: [app], historyFile: file, notified: [:], enabled: { true },
                                        inspect: { url, previous in
                // Another instance of Cull saved the confirmation before this scan finished.
                let updated = ["signers": [url.path: newTeam]]
                do { try JSONEncoder().encode(updated).write(to: file, options: .atomic) }
                catch { Issue.record(error) }
                return TrustCheck(.developerID, signer: newTeam, previous: previous)
            }) { _ in Issue.record("The change was already confirmed") }
        }
        #expect(try SigningHistory.load(from: file)[app.id] == newTeam)
    }
}
