import CullCore
import Foundation

/// `Cull --selftest`: proves removal and undo on this Mac without touching anything of yours. It
/// makes a throwaway app in ~/Applications with files in ~/Library, removes it the way the window
/// does, checks that every piece reached the Trash, puts it all back, checks again, and deletes
/// what it made. If the plan holds anything it did not make, it stops before removing.
@MainActor
enum SelfTest {
    /// `Cull --selftest-finder`: proves this copy of Cull may ask Finder to move things, which is
    /// how apps that macOS protects get removed. It hands Finder one throwaway app, checks that
    /// it reached the Trash, and puts it back. macOS asks once whether Cull may control Finder,
    /// so this one needs somebody at the screen and is not part of `--selftest`.
    static func runFinder() async -> Bool {
        let tag = UUID().uuidString.lowercased()
        let folder = URL.homeDirectory.appending(path: "Applications")
        let madeFolder = !FileManager.default.fileExists(atPath: folder.path)
        let app = folder.appending(path: "Cull Finder Test \(tag).app")
        let file = app.appending(path: "Contents/note.txt")
        let text = Data("made by Cull's Finder self-test \(tag)".utf8)
        var passed = true
        var disposable = [app]
        func check(_ what: String, _ isTrue: Bool) {
            print(isTrue ? "  ok    \(what)" : "  FAIL  \(what)")
            if !isTrue { passed = false }
        }
        func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
        defer {
            // Only ever what was made here: every one of these paths carries this run's tag.
            for url in disposable where url.path.contains(tag) { try? FileManager.default.removeItem(at: url) }
            if madeFolder { _ = rmdir(folder.path) }
        }

        print("Making a throwaway app, \(app.lastPathComponent)")
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: file)
        } catch {
            check("made the throwaway app (\(error.localizedDescription))", false)
            return false
        }

        print("Ask Finder to move it to the Trash (macOS may ask whether Cull may control Finder)")
        let trasher = SystemTrasher()
        let outcome = await trasher.trashThroughFinder([app])
        check("Finder took it\(outcome.failed[app].map { " (\($0))" } ?? "")", outcome.failed.isEmpty && !exists(app))
        guard let trashed = outcome.locations[app] else {
            check("Finder said where it went", false)
            return false
        }
        disposable.append(trashed)
        check("it is in the Trash", exists(trashed) && trashed.path.contains("/.Trash"))

        print("Put it back")
        let failures = await trasher.putBack([Receipt.Item(original: app, trashed: trashed)])
        check("it is back where it was\(failures[app].map { " (\($0))" } ?? "")", failures.isEmpty && exists(app))
        check("it holds what it held", (try? Data(contentsOf: file)) == text)
        check("nothing is left in the Trash", !exists(trashed))
        print(passed ? "Passed. The throwaway app has been deleted." : "Failed. The throwaway app has been deleted.")
        return passed
    }

    static func run() async -> Bool {
        let tag = UUID().uuidString.lowercased()
        let name = "Cull Self Test \(tag)"
        let id = "dev.melkey.cullselftest.\(tag)"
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
        let policy = RemovalPolicy()
        guard policy.permitsApp(app), leftovers.allSatisfy(policy.permitsLeftover),
              !disposable.contains(where: { FileManager.default.fileExists(atPath: $0.path) }) else { return false }
        func check(_ what: String, _ isTrue: Bool) {
            print(isTrue ? "  ok    \(what)" : "  FAIL  \(what)")
            if !isTrue { passed = false }
        }
        func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
        defer {
            // Only ever what was made here: every one of these paths carries this run's tag.
            for url in disposable where url.path.contains(tag) { try? FileManager.default.removeItem(at: url) }
            if madeFolder { _ = rmdir(folder.path) }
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

        // The same model as the window, with a private log and Undo history for this run.
        let session = FileManager.default.temporaryDirectory.appending(path: "cull-selftest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: session) }
        let store = ReceiptStore(file: session.appending(path: "receipts.json"))
        let model = AppModel(receiptStore: store, preferences: nil)
        model.animates = false
        model.isWelcoming = false
        let log = ActivityLog(file: session.appending(path: "activity.log"))
        model.activity = log

        print("Scan and review")
        await model.scan()
        guard let found = model.apps.first(where: { $0.url.path == app.path }) else {
            check("the scan lists the app", false)
            return false
        }
        check("the scan lists the app", true)
        let bundleBytes = found.measuringIfNeeded().size
        // Exercise the same handoff as dropping an app onto the window.
        await model.inspect([found.url])?.value
        guard let target = model.inspection, target.id == found.id, target.listed else { return false }
        model.inspection = nil
        await model.review(only: target)
        guard var appOnly = model.plan, appOnly.entries.map(\.app.url) == [found.url] else { return false }
        let expected = Set(leftovers.map(\.path))
        check("the plan holds its 3 Library files and nothing else",
              Set(appOnly.entries.flatMap { $0.items.map(\.leftover.url.path) }) == expected)
        check("inspection includes all 3 test files by default",
              Set(appOnly.requests.flatMap(\.leftovers).map(\.path)) == expected)
        appOnly.setAllFilesIncluded(false)
        check("App only keeps all 3 test files",
              appOnly.requests.first?.leftovers.isEmpty == true && appOnly.totalBytes == bundleBytes)
        guard passed else { return false }

        print("Move just the app and undo")
        await model.remove(appOnly)
        guard let single = model.receipts.first, single.items.map(\.original) == [found.url] else { return false }
        disposable += single.items.map(\.trashed)
        check("only the app moved", !exists(app) && leftovers.allSatisfy(exists) && model.outcome == nil)
        check("Undo matches the moved app", model.lastRemoval?.receipts == [single] && model.lastRemoval?.bytes == bundleBytes)
        check("all 3 Library files are unchanged", files.dropFirst().map { try? Data(contentsOf: $0) } == Array(before.dropFirst()))
        await model.restore([single])
        check("the app came back", files.map { try? Data(contentsOf: $0) } == before && model.outcome == nil)
        check("the first receipt is retired", store.load().isEmpty && !single.items.contains { exists($0.trashed) })
        guard passed else { return false }

        model.selection = [found.id]
        await model.review()
        guard let plan = model.plan, plan.entries.map(\.app.url) == [found.url],
              Set(plan.entries.flatMap { $0.items.map(\.leftover.url.path) }) == expected else { return false }
        check("a fresh selection includes all 3 test files by default",
              Set(plan.requests.flatMap(\.leftovers).map(\.path)) == expected)
        guard passed else { return false }

        print("Remove")
        await model.remove(plan)
        let receipt = model.receipts.first { $0.appName == found.name }
        disposable += receipt?.items.map(\.trashed) ?? []
        check("the app and its files are gone from where they were", !disposable.prefix(4).contains(where: exists))
        check("a receipt lists all 4 pieces", receipt?.items.count == 4)
        check("every piece is in the Trash", receipt?.items.allSatisfy { exists($0.trashed) && $0.trashed.path.contains("/.Trash") } == true)
        check("nothing was reported as failed", model.outcome == nil)
        guard let receipt else { return false }
        check("the private Undo history contains just this receipt", store.load() == [receipt])

        print("Undo")
        await model.restore([receipt])
        check("every piece is back where it was", (disposable.prefix(4)).allSatisfy(exists))
        check("the files hold what they held", files.map { try? Data(contentsOf: $0) } == before)
        check("nothing is left in the Trash", !receipt.items.contains { exists($0.trashed) })
        check("the receipt is retired", !model.receipts.contains { $0.id == receipt.id } && store.load().isEmpty)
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
