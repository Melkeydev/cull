import CullCore
import Foundation

/// `Cull --selftest`: proves removal and undo on this Mac without touching anything of yours. It
/// makes a throwaway app in ~/Applications with files in ~/Library, removes it the way the window
/// does, checks that every piece reached the Trash, puts it all back, checks again, and deletes
/// what it made. If the plan holds anything it did not make, it stops before removing.
@MainActor
enum SelfTest {
    static func run() async -> Bool {
        let tag = UUID().uuidString.prefix(8).lowercased()
        let name = "Cull Self Test \(tag)"
        let id = "dev.melkey.cull.selftest.\(tag)"
        let folder = URL.homeDirectory.appending(path: "Applications")
        let madeFolder = !FileManager.default.fileExists(atPath: folder.path)
        let app = folder.appending(path: "\(name).app")
        let leftovers = [
            URL.libraryDirectory.appending(path: "Preferences/\(id).plist"),
            URL.libraryDirectory.appending(path: "Caches/\(id)"),
            URL.libraryDirectory.appending(path: "Application Support/\(name)"),
        ]
        let files = [
            app.appending(path: "Contents/Info.plist"), leftovers[0],
            leftovers[1].appending(path: "cache.db"), leftovers[2].appending(path: "settings.json"),
        ]
        var passed = true
        var disposable = [app] + leftovers
        func check(_ what: String, _ isTrue: Bool) {
            print(isTrue ? "  ok    \(what)" : "  FAIL  \(what)")
            if !isTrue { passed = false }
        }
        func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
        defer {
            // Only ever what was made here: every one of these paths carries this run's tag.
            for url in disposable where url.path.contains(tag) { try? FileManager.default.removeItem(at: url) }
            if madeFolder { try? FileManager.default.removeItem(at: folder) }
        }

        print("Making a throwaway app, \(name), with 3 files in the Library")
        do {
            let plist: [String: Any] = ["CFBundleIdentifier": id, "CFBundleName": name, "CFBundleShortVersionString": "1.0"]
            for (index, file) in files.enumerated() {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                let data = index == 0
                    ? try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                    : Data("made by Cull's self-test \(tag)".utf8)
                try data.write(to: file)
            }
        } catch {
            check("made the throwaway files (\(error.localizedDescription))", false)
            return false
        }
        let before = files.map { try? Data(contentsOf: $0) }

        let model = AppModel()
        model.animates = false
        model.isWelcoming = false
        let log = ActivityLog(file: FileManager.default.temporaryDirectory.appending(path: "cull-selftest-\(tag)/activity.log"))
        defer { try? FileManager.default.removeItem(at: log.file.deletingLastPathComponent()) }
        model.activity = log

        print("Scan and review")
        await model.scan()
        guard let found = model.apps.first(where: { $0.url.path == app.path }) else {
            check("the scan lists the app", false)
            return false
        }
        check("the scan lists the app", true)
        model.selection = [found.id]
        await model.review()
        let planned = Set(model.plan?.entries.flatMap { $0.items.map(\.leftover.url.path) } ?? [])
        check("the plan holds its 3 Library files and nothing else", planned == Set(leftovers.map(\.path)))
        guard let plan = model.plan, plan.entries.map(\.app.url) == [found.url], passed else { return false }

        print("Remove")
        await model.remove(plan)
        let receipt = model.receipts.first { $0.appName == found.name }
        disposable += receipt?.items.map(\.trashed) ?? []
        check("the app and its files are gone from where they were", !disposable.prefix(4).contains(where: exists))
        check("a receipt lists all 4 pieces", receipt?.items.count == 4)
        check("every piece is in the Trash", receipt?.items.allSatisfy { exists($0.trashed) && $0.trashed.path.contains("/.Trash") } == true)
        check("nothing was reported as failed", model.outcome == nil)
        guard let receipt else { return false }

        print("Undo")
        await model.restore([receipt])
        check("every piece is back where it was", (disposable.prefix(4)).allSatisfy(exists))
        check("the files hold what they held", files.map { try? Data(contentsOf: $0) } == before)
        check("nothing is left in the Trash", !receipt.items.contains { exists($0.trashed) })
        check("the receipt is retired", !model.receipts.contains { $0.id == receipt.id })
        check("nothing was reported as failed", model.outcome == nil)

        if model.keepsLog {
            print("Activity log")
            let entries = log.recent(50)
            let moved = entries.filter { $0.event == ActivityLog.Event.moved.rawValue }.map(\.detail)
            check("one line for the removal", entries.contains { $0.event == "removed" && $0.detail.hasPrefix(found.name) })
            check("one line for each piece, with where it went", receipt.items.allSatisfy { item in
                moved.contains("\(item.original.path) → \(item.trashed.path)")
            })
            check("one line for the undo", entries.contains { $0.event == "put back" && $0.detail.hasPrefix(found.name) })
        } else {
            print("Activity log is turned off, so its lines were not checked")
        }
        print(passed ? "Passed. The throwaway app and its files have been deleted." : "Failed. The throwaway app and its files have been deleted.")
        return passed
    }
}
