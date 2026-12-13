import Foundation

/// A plain text record of what Cull did, one line per event: when, what kind, and the details,
/// separated by tabs. It is a file in `~/Library/Logs/Cull` on this Mac and nothing ever sends it
/// anywhere. Whether to keep it is the caller's choice; this type only writes and reads.
public struct ActivityLog: Sendable {
    public enum Event: String, Sendable {
        case opened, scan, review, removed, moved, problem, restored = "put back", setting, security, reminder
    }

    public struct Entry: Sendable, Hashable {
        public let date: Date
        public let event: String
        public let detail: String
    }

    public let file: URL
    /// The size at which the file is set aside as `activity.1.log` and a new one begun. One older
    /// file is kept, so the log never holds much more than twice this.
    public var limit: Int

    public init(file: URL = .libraryDirectory.appending(path: "Logs/Cull/activity.log"), limit: Int = 1_000_000) {
        self.file = file
        self.limit = limit
    }

    var older: URL { file.deletingPathExtension().appendingPathExtension("1.log") }

    public func record(_ event: Event, _ detail: String = "", at date: Date = .now) {
        let line = [date.formatted(Self.stamp), event.rawValue, detail]
            .map { $0.split(whereSeparator: { $0 == "\t" || $0.isNewline }).joined(separator: " ") }
            .joined(separator: "\t") + "\n"
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var status = stat()
        if stat(file.path, &status) == 0, status.st_size >= limit {
            try? FileManager.default.removeItem(at: older)
            try? FileManager.default.moveItem(at: file, to: older)
        }
        // Appended in one write, so a line from the reminder's process cannot land inside another.
        let descriptor = open(file.path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
        guard descriptor >= 0 else { return }
        defer { close(descriptor) }
        _ = line.withCString { write(descriptor, $0, strlen($0)) }
    }

    /// The latest entries, newest first.
    public func recent(_ count: Int) -> [Entry] {
        var lines = Self.lines(of: file)
        if lines.count < count { lines = Self.lines(of: older) + lines }
        return lines.suffix(count).reversed().compactMap(Entry.init)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: older)
    }

    /// Local time with its offset from UTC, so a line means the same thing read anywhere.
    static let stamp = Date.ISO8601FormatStyle(timeZone: .current)

    private static func lines(of file: URL) -> [Substring] {
        ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n")
    }
}

extension ActivityLog.Entry {
    init?(_ line: Substring) {
        let fields = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
        guard fields.count >= 2, let date = try? Date(String(fields[0]), strategy: ActivityLog.stamp) else { return nil }
        self.init(date: date, event: String(fields[1]), detail: fields.count > 2 ? String(fields[2]) : "")
    }
}
