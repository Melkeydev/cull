import CullCore
import Foundation
import Testing
@testable import Cull

@Suite struct NotificationScheduleTests {
    let executable = "/Applications/Cull.app/Contents/MacOS/Cull"
    let moved = "/Applications/Tools/Cull.app/Contents/MacOS/Cull"

    @Test func signingAlertsCanMoveAndTurnOffWithoutChangingTheReminder() throws {
        let fixture = AppFixture()
        defer { fixture.cleanUp() }
        var commands: [[String]] = []
        func schedule(_ job: NotificationJob) -> NotificationSchedule {
            NotificationSchedule(job: job, file: fixture.root.appending(path: job.plistURL.lastPathComponent)) {
                commands.append($0)
                return 0
            }
        }
        let alerts = schedule(.signingAlerts)
        let monthly = schedule(.reminder)
        #expect(monthly.install(executable) == nil)
        #expect(alerts.install(executable) == nil)
        #expect(alerts.installedExecutable == executable)
        #expect(alerts.install(moved) == nil)
        #expect(alerts.installedExecutable == moved)
        #expect(alerts.remove() == nil)
        #expect(alerts.installedExecutable == nil)
        #expect(monthly.installedExecutable == executable)
        try #require(commands.compactMap(\.first) == ["bootstrap", "bootstrap", "bootout", "bootstrap", "bootout"])
        #expect(commands[2].last?.hasSuffix("/" + NotificationJob.signingAlerts.label) == true)
        #expect(commands[3].last == alerts.file.path)
    }

    @Test func failedInstallationLeavesNoScheduleAndAFailedMoveReloadsTheOldJob() throws {
        let fixture = AppFixture()
        defer { fixture.cleanUp() }
        let file = fixture.root.appending(path: "alerts.plist")
        let job = NotificationJob.signingAlerts
        var loaded: [String] = []
        let schedule = NotificationSchedule(job: job, file: file) { args in
            guard args.first == "bootstrap" else { return 0 }
            guard let bytes = try? Data(contentsOf: file), let path = job.executable(in: bytes) else { return 1 }
            loaded.append(path)
            return path == moved ? 1 : 0
        }
        #expect(schedule.install(moved) != nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        let original = try job.plist(executable: executable)
        try original.write(to: file)
        #expect(schedule.install(moved) != nil)
        #expect(try Data(contentsOf: file) == original)
        #expect(loaded == [moved, moved, executable])
    }

    @Test func aLaunchctlFailureDoesNotDeleteAnActiveSchedule() throws {
        let fixture = AppFixture()
        defer { fixture.cleanUp() }
        try FileManager.default.createDirectory(at: fixture.root, withIntermediateDirectories: true)
        let file = fixture.root.appending(path: "alerts.plist")
        let original = try NotificationJob.signingAlerts.plist(executable: executable)
        try original.write(to: file)
        let schedule = NotificationSchedule(job: .signingAlerts, file: file) { _ in -1 }
        #expect(schedule.remove() != nil)
        #expect(schedule.install(moved) != nil)
        #expect(try Data(contentsOf: file) == original)
    }

    @Test func neverOverwriteAnotherScheduleOrFollowALink() throws {
        let fixture = AppFixture()
        defer { fixture.cleanUp() }
        try FileManager.default.createDirectory(at: fixture.root, withIntermediateDirectories: true)
        let other = fixture.root.appending(path: "other.plist")
        let real = try NotificationJob.reminder.plist(executable: executable)
        try real.write(to: other)
        let link = fixture.root.appending(path: "redirect.plist")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: other)
        for file in [other, link] {
            let schedule = NotificationSchedule(job: .signingAlerts, file: file) { _ in
                Issue.record("No launchctl operation is allowed for a foreign job")
                return -1
            }
            #expect(schedule.installedExecutable == nil)
            #expect(schedule.install(executable) != nil)
            _ = schedule.remove()
            #expect(try Data(contentsOf: file) == real)
        }
    }

    @MainActor @Test func previewFixturesCannotRequestPermissionOrInterruptAReview() async {
        let model = AppFixture().model([])
        await model.setSigningAlerts(true)
        #expect(!model.alertsEnabled && model.alertsProblem == nil)
        await model.start { _ in ([], .off) }
        let prior = model.signingReviewID
        let plan = RemovalPlan(entries: [])
        model.plan = plan
        model.signingReviewRequested = true
        await model.openSigningAlert { _ in
            Issue.record("An open review must not be interrupted")
            return ([], .off)
        }
        #expect(model.signingReviewRequested && model.plan?.id == plan.id)
        #expect(model.signingReviewID == prior)
        model.plan = nil
        #expect(model.canOpenSigningAlert)
        await model.openSigningAlert { _ in ([], .off) }
        #expect(!model.signingReviewRequested && model.mode == .security)
        #expect(model.signingReviewID != prior && model.plan == nil)
    }
}
