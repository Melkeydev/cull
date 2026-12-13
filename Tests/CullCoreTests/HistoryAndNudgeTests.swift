import Foundation
import SQLite3
import Testing
@testable import CullCore

@Suite struct UsageHistoryTests {
    /// A database shaped like the system's usage log, with the given (stream, app, start, end) rows.
    func makeDatabase(in box: Sandbox, rows: [(String, String?, Double, Double)]) throws -> URL {
        let url = box.root.appending(path: "knowledgeC.db")
        var connection: OpaquePointer?
        #expect(sqlite3_open(url.path, &connection) == SQLITE_OK)
        defer { sqlite3_close(connection) }
        var sql = "CREATE TABLE ZOBJECT (ZSTREAMNAME TEXT, ZVALUESTRING TEXT, ZSTARTDATE REAL, ZENDDATE REAL);"
        for (stream, app, start, end) in rows {
            sql += "INSERT INTO ZOBJECT VALUES ('\(stream)', \(app.map { "'\($0)'" } ?? "NULL"), \(start), \(end));"
        }
        #expect(sqlite3_exec(connection, sql, nil, nil, nil) == SQLITE_OK)
        return url
    }

    @Test func sumsTimeAndKeepsTheLatestUsePerApp() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let database = try makeDatabase(in: box, rows: [
            ("/app/usage", "com.acme.Editor", 1000, 1600),
            ("/app/usage", "com.acme.Editor", 5000, 5300),
            ("/app/usage", "com.acme.other", 2000, 2060),
            ("/app/inFocus", "com.acme.ignored", 9000, 9900),
            ("/app/usage", nil, 100, 200),
        ])
        let uses = try UsageHistory.read(from: database)
        #expect(uses.count == 2)
        #expect(uses["com.acme.editor"] == RecentUse(lastUsed: Date(timeIntervalSinceReferenceDate: 5300), seconds: 900))
        #expect(uses["com.acme.other"]?.seconds == 60)
    }

    @Test func aMissingOrForeignDatabaseIsAnErrorNotAnEmptyAnswer() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        #expect(throws: UsageHistory.Failure.noAccess) {
            try UsageHistory.read(from: box.root.appending(path: "absent.db"))
        }
        let notADatabase = try box.touch("junk.db", in: box.root)
        #expect(throws: UsageHistory.Failure.self) { try UsageHistory.read(from: notADatabase) }
    }

    @Test func recentUseOverridesAStaleOpenRecordInTheScan() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.makeApp("Editor.app", bundleID: "com.acme.Editor")
        try box.makeApp("Other.app", bundleID: "com.acme.other")
        let lastWeek = Date.now.addingTimeInterval(-7 * 86_400)

        var scanner = AppScanner(roots: [box.apps], userLibrary: box.userLibrary)
        scanner.history = ["com.acme.editor": RecentUse(lastUsed: lastWeek, seconds: 7200)]
        let apps = scanner.scan()
        let editor = try #require(apps.first { $0.name == "Editor" })
        #expect(editor.usage == .opened(lastWeek))
        #expect(editor.recentUse == 7200)
        #expect(apps.first { $0.name == "Other" }?.recentUse == nil)
    }
}

@Suite struct NudgeTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func app(_ name: String, idleDays: Double, size: Int64, running: Bool = false) -> AppInfo {
        AppInfo(
            url: URL(filePath: "/Applications/\(name).app"), name: name, bundleID: nil, size: size,
            usage: running ? .running : .opened(now.addingTimeInterval(-idleDays * 86_400)))
    }

    @Test func speaksOnlyWhenSomethingHasBeenIdleLongEnough() {
        let apps = [app("Old", idleDays: 400, size: 2_000_000_000), app("Older", idleDays: 900, size: 500_000_000),
                    app("Fresh", idleDays: 3, size: 9_000_000_000), app("Busy", idleDays: 0, size: 1, running: true)]
        let message = NudgeAgent.message(for: apps, idleDays: 180, idleLabel: "6 months", now: now)
        #expect(message?.title == "2 apps unused for 6 months or more")
        #expect(message?.body == "They take up 2.5 GB. Open Cull to review them.")
        #expect(NudgeAgent.message(for: [apps[2], apps[3]], idleDays: 180, idleLabel: "6 months", now: now) == nil)
    }

    @Test func jobRunsTheGivenExecutableMonthly() throws {
        let data = try NudgeAgent.plist(executable: "/Applications/Cull.app/Contents/MacOS/Cull")
        let job = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(job["Label"] as? String == "dev.melkey.Cull.nudge")
        #expect(job["ProgramArguments"] as? [String] == ["/Applications/Cull.app/Contents/MacOS/Cull", "--nudge"])
        #expect(job["StartCalendarInterval"] as? [String: Int] == ["Day": 1, "Hour": 10, "Minute": 0])
    }
}
