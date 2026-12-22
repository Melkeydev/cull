import Foundation
import Testing
@testable import CullCore

@Suite struct LookupTests {
    @Test func findsRecentAppsByNameAndIdentifierDespiteAge() {
        let calendar = AppInfo(url: URL(filePath: "/Calendar.app"), name: "Calendar",
                               bundleName: "Café Calendar", bundleID: "org.example.schedule", usage: .opened(.now))
        let browser = AppInfo(url: URL(filePath: "/Browser.app"), name: "Browser",
                              bundleID: "net.example.browser", usage: .running)
        let list = AppInventory([calendar, browser])
        #expect(list.matching("   cafe ") == [calendar])
        #expect(list.matching("SCHEDULE") == [calendar])
        #expect(list.matching("Browser.app") == [browser])
        #expect(list.matching("   ") == list.apps)
        #expect(list.matching("absent").isEmpty)
    }

    @Test func anyCopyMatchesOnlyOnce() throws {
        let a = AppInfo(url: URL(filePath: "/Main.app"), name: "Main", bundleID: "one.shared.id", size: 10, usage: .running)
        let b = AppInfo(url: URL(filePath: "/Archive.app"), name: "Archive", bundleID: "ONE.SHARED.ID", size: 20)
        let list = AppInventory([a, b])
        let match = try #require(list.matching("archive").first)
        #expect(match.name == a.name)
        #expect(match.size == 30)
        #expect(list.matching("shared").count == 1)
        #expect(list.copies[match.id]?.map(\.id) == [a.id, b.id])
    }

    @Test func groupUsesTheLatestActivityButOnlyCountsEligibleBytes() throws {
        let a = AppInfo(url: URL(filePath: "/Allowed.app"), name: "A", bundleID: "one.shared.id",
                        size: 10, usage: .opened(.distantPast))
        let b = AppInfo(url: URL(filePath: "/Other.app"), name: "B", bundleID: "one.shared.id",
                        size: 90, usage: .opened(.now))
        let list = AppInventory([a, b])
        let result = try #require(list.suggestions(eligible: [a.id]).first)
        #expect(result.idleDays() == 0)
        #expect(result.size == 10)
        #expect(list.apps.first?.size == 100)
        #expect(list.suggestions(eligible: []).isEmpty)
    }

    @Test func anAbsenceOfDatesIsNotEvidenceOfInactivity() {
        let undated = AppInfo(url: URL(filePath: "/Unknown.app"), name: "Unknown", bundleID: "sample.test")
        let old = AppInfo(url: URL(filePath: "/Old.app"), name: "Old", bundleID: "sample.test", installed: .distantPast)
        let live = AppInfo(url: URL(filePath: "/Busy.app"), name: "Busy", bundleID: "sample.test", usage: .running)
        #expect(undated.idleDays() == 0)
        #expect(AppInventory([old, undated]).apps.first?.idleDays() == 0)
        #expect(AppInventory([undated, live]).apps.first?.usage == .running)
        #expect(NudgeAgent.message(for: [undated], idleDays: 180, idleLabel: "6 months") == nil)
    }
}
