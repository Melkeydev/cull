import Foundation
import Testing
@testable import CullCore

@Suite struct ActivityLogTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "cull-log-\(UUID().uuidString)")
    var log: ActivityLog { ActivityLog(file: folder.appending(path: "Logs/activity.log")) }

    @Test func whatIsRecordedComesBackNewestFirst() {
        defer { try? FileManager.default.removeItem(at: folder) }
        let noon = Date(timeIntervalSince1970: 1_800_000_000)
        log.record(.scan, "57 apps", at: noon)
        log.record(.removed, "Sample, 1.2 GB", at: noon + 60)
        log.record(.opened, at: noon + 120)

        let entries = log.recent(10)
        #expect(entries.map(\.event) == ["opened", "removed", "scan"])
        #expect(entries.map(\.detail) == ["", "Sample, 1.2 GB", "57 apps"])
        #expect(entries.map(\.date) == [noon + 120, noon + 60, noon])
        #expect(log.recent(2).map(\.event) == ["opened", "removed"])
    }

    @Test func anEventStaysOnOneLineWhateverItsDetailHolds() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        log.record(.problem, "Odd\tName.app: could not\nbe moved")
        log.record(.scan, "after")

        let text = try String(contentsOf: log.file, encoding: .utf8)
        #expect(text.split(separator: "\n").count == 2)
        #expect(log.recent(10).map(\.detail) == ["after", "Odd Name.app: could not be moved"])
    }

    @Test func aFullFileIsSetAsideOnceAndTheOneBeforeItDropped() {
        defer { try? FileManager.default.removeItem(at: folder) }
        var log = log
        log.limit = 200
        for index in 0..<30 { log.record(.scan, "pass \(index)") }

        let names = (try? FileManager.default.contentsOfDirectory(atPath: log.file.deletingLastPathComponent().path)) ?? []
        #expect(Set(names) == ["activity.log", "activity.1.log"])
        let kept = log.recent(100).map(\.detail)
        #expect(kept.first == "pass 29")
        #expect(kept.count < 30)
        // Nothing missing between the two files.
        #expect(kept == (30 - kept.count..<30).reversed().map { "pass \($0)" })
    }

    @Test func clearingLeavesNothingBehind() {
        defer { try? FileManager.default.removeItem(at: folder) }
        var log = log
        log.limit = 100
        for index in 0..<10 { log.record(.scan, "pass \(index)") }
        log.clear()

        #expect(log.recent(10).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: log.file.path))
        #expect(!FileManager.default.fileExists(atPath: log.older.path))
    }

    @Test func onlyItsOwnerCanReadTheFile() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        log.record(.opened)
        let mode = try FileManager.default.attributesOfItem(atPath: log.file.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }
}
