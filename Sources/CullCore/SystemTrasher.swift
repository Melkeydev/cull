import Foundation

/// Moves items to the Trash and back directly, and hands anything it is not allowed to move to
/// Finder, which may ask for an administrator password once per batch. No privileged helper.
public struct SystemTrasher: Trasher {
    public init() {}

    public func trash(_ urls: [URL]) async -> TrashOutcome {
        var outcome = TrashOutcome()
        var reasons: [URL: String] = [:]
        for url in urls where Self.exists(url) {
            do {
                var trashed: NSURL?
                try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
                if let trashed { outcome.locations[url] = trashed as URL }
            } catch {
                reasons[url] = error.localizedDescription
            }
        }
        guard !reasons.isEmpty else { return outcome }

        // macOS blocks apps from moving most other apps; Finder is allowed to.
        let finder = await trashThroughFinder(urls.filter { reasons[$0] != nil }, reasons: reasons)
        outcome.locations.merge(finder.locations) { $1 }
        outcome.failed = finder.failed
        return outcome
    }

    /// Asks Finder to move these to the Trash. `trash` does this for whatever it may not move
    /// itself; the Finder self-test calls it directly, to prove this copy of Cull may ask.
    public func trashThroughFinder(_ urls: [URL], reasons: [URL: String] = [:]) async -> TrashOutcome {
        var outcome = TrashOutcome()
        let finder = await Self.runFinder(Self.trashScript, urls.map(\.path))
        let landed = finder.output.split(separator: "\n").map { URL(filePath: String($0)) }
        for (index, url) in urls.enumerated() {
            if Self.exists(url) {
                outcome.failed[url] = finder.error ?? reasons[url] ?? "Finder could not move it."
            } else if landed.count == urls.count {
                outcome.locations[url] = landed[index]
            }
        }
        return outcome
    }

    public func putBack(_ items: [Receipt.Item]) async -> [URL: String] {
        var failures: [URL: String] = [:]
        var forFinder: [Receipt.Item] = []
        for item in items {
            if Self.exists(item.original) {
                failures[item.original] = "Something else is already there."
            } else if !Self.exists(item.trashed) {
                failures[item.original] = "No longer in the Trash."
            } else {
                do {
                    try FileManager.default.moveItem(at: item.trashed, to: item.original)
                } catch {
                    forFinder.append(item)
                    failures[item.original] = error.localizedDescription
                }
            }
        }
        guard !forFinder.isEmpty else { return failures }

        let arguments = forFinder.flatMap {
            [$0.trashed.path, $0.original.deletingLastPathComponent().path, $0.original.lastPathComponent]
        }
        let finder = await Self.runFinder(Self.putBackScript, arguments)
        for item in forFinder {
            if Self.exists(item.original) {
                failures[item.original] = nil
            } else if let error = finder.error {
                failures[item.original] = error
            }
        }
        return failures
    }

    private static func exists(_ url: URL) -> Bool {
        (try? url.checkResourceIsReachable()) == true
    }

    // Paths travel as arguments, never inside the script text.

    /// Trashes every argument and prints where each one landed, one path per line.
    static let trashScript = """
        on run arguments
            set targets to {}
            repeat with argument in arguments
                set end of targets to (POSIX file (contents of argument)) as alias
            end repeat
            tell application "Finder" to set trashed to delete targets
            if class of trashed is not list then set trashed to {trashed}
            set output to ""
            repeat with trashedItem in trashed
                set output to output & POSIX path of (trashedItem as alias) & linefeed
            end repeat
            return output
        end run
        """

    /// Arguments come in threes: the item in the Trash, the folder to move it to, the name it had.
    static let putBackScript = """
        on run arguments
            repeat with n from 1 to (count of arguments) by 3
                set source to (POSIX file (item n of arguments)) as alias
                set destination to (POSIX file (item (n + 1) of arguments)) as alias
                set wantedName to item (n + 2) of arguments
                tell application "Finder"
                    set restored to move source to destination
                    if name of restored is not wantedName then set name of restored to wantedName
                end tell
            end repeat
        end run
        """

    private static func runFinder(_ script: String, _ arguments: [String]) async -> (output: String, error: String?) {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/osascript")
        process.arguments = ["-e", script, "--"] + arguments
        let output = Pipe(), errors = Pipe()
        process.standardOutput = output
        process.standardError = errors

        return await withCheckedContinuation { continuation in
            process.terminationHandler = { process in
                let printed = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                let complaint = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                continuation.resume(returning: (printed, process.terminationStatus == 0 ? nil : explain(complaint)))
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(returning: ("", error.localizedDescription))
            }
        }
    }

    private static func explain(_ osascriptError: String) -> String {
        if osascriptError.contains("-1743") {
            return "Cull is not allowed to control Finder. Allow it in System Settings › Privacy & Security › Automation."
        }
        if osascriptError.contains("-128") {
            return "Cancelled at the Finder password prompt."
        }
        if osascriptError.contains("-5000") {
            return "macOS wants your password for this, and Finder would not ask for it on Cull's behalf."
        }
        // Whatever Finder said, so an unexpected refusal can be told apart from the two above.
        let said = osascriptError.split(separator: "\n").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return said.isEmpty ? "Finder could not move it." : "Finder could not move it: \(said)"
    }
}
