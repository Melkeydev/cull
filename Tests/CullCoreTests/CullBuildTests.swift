import Foundation
import Testing
@testable import CullCore

@Suite struct CullBuildTests {
    @Test func ordinaryBuildKeepsItsExistingFilesAndJob() {
        #expect(CullBuild.current == .release)
        #expect(CullBuild.release.rawValue == "dev.melkey.Cull")
        #expect(ActivityLog().file == URL.libraryDirectory.appending(path: "Logs/Cull/activity.log"))
        #expect(ReceiptStore().file == URL.applicationSupportDirectory.appending(path: "Cull/receipts.json"))
        #expect(SigningHistory.file == URL.applicationSupportDirectory.appending(path: "Cull/signers.json"))
        #expect(NudgeAgent.plistURL == URL.libraryDirectory.appending(path: "LaunchAgents/dev.melkey.Cull.nudge.plist"))
    }

    @Test func previewHasItsOwnIdentityAndFolders() throws {
        let preview = try #require(CullBuild(rawValue: "dev.melkey.CullPreview"))
        #expect(preview.name == "Cull Preview")
        #expect(preview.support == URL.applicationSupportDirectory.appending(path: "Cull Preview"))
        #expect(preview.log == URL.libraryDirectory.appending(path: "Logs/Cull Preview/activity.log"))
        #expect(preview.reminderLabel == "dev.melkey.CullPreview.nudge")
        #expect(preview.signingAlertsLabel == "dev.melkey.CullPreview.signing-alerts")
    }

    @Test func neitherBuildCanRemoveTheOtherEvenWhenRenamed() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let apps = try CullBuild.allCases.map { build in
            let id = build.rawValue.lowercased()
            let url = try box.makeApp("Renamed \(build.name).app", bundleID: id)
            return AppInfo(url: url, name: "Renamed", bundleID: id)
        }
        #expect(apps.allSatisfy { $0.isCull })
        #expect(!box.app("Editor", id: "dev.melkey.CullEditor").isCull)
        let remover = Remover(policy: box.policy, trasher: FakeTrasher(in: box), runningBundles: { [] })
        let report = await remover.remove(apps.map { RemovalRequest(app: $0.url, leftovers: []) })
        #expect(report.removed.isEmpty)
        #expect(Set(report.failed.keys) == Set(apps.map(\.url)))
        #expect(apps.allSatisfy { FileManager.default.fileExists(atPath: $0.url.path) })
    }

    @Test func anotherAppCannotClaimEitherBuildsData() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        for build in CullBuild.allCases {
            let id = "com.example.other"
            let namesake = box.app(build.name, id: id, bundleName: build.rawValue)
            let files = try [
                "Application Support/\(build.name)", "Logs/\(build.name)",
                "Preferences/\(build.rawValue).plist", "LaunchAgents/\(build.reminderLabel).plist",
                "LaunchAgents/\(build.signingAlertsLabel).plist",
            ].map { try box.touch($0, in: box.userLibrary) }
            let ownFile = try box.touch("Preferences/\(id).plist", in: box.userLibrary)
            let found = box.finder.find(for: [namesake], installed: [namesake])
            #expect(found[namesake.id]?.map(\.url) == [ownFile])
            #expect(files.allSatisfy { !box.policy.permitsLeftover($0) })
            #expect(box.policy.permitsLeftover(ownFile))
        }
    }
}
