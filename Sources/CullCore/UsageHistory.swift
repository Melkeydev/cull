import Foundation
import SQLite3

public struct RecentUse: Sendable, Hashable {
    public let lastUsed: Date
    /// Time spent in the app over the period the system keeps, usually the last few weeks.
    public let seconds: TimeInterval

    public init(lastUsed: Date, seconds: TimeInterval) {
        self.lastUsed = lastUsed
        self.seconds = seconds
    }
}

/// The system's own record of which apps were in use and for how long: the data behind Screen
/// Time. Unlike Spotlight's open date it also sees apps launched at login. It is optional because
/// macOS only lets an app read it once the user grants Full Disk Access.
public enum UsageHistory {
    public static let database = URL.libraryDirectory.appending(path: "Application Support/Knowledge/knowledgeC.db")

    public enum Failure: Error, Equatable {
        /// macOS refused: Full Disk Access has not been granted.
        case noAccess
        case unreadable(String)
    }

    /// Recent use per app, keyed by lowercased bundle identifier.
    public static func read(from database: URL = database) throws -> [String: RecentUse] {
        guard FileManager.default.isReadableFile(atPath: database.path) else { throw Failure.noAccess }

        var connection: OpaquePointer?
        defer { sqlite3_close(connection) }
        let address = "file:" + database.path(percentEncoded: true) + "?mode=ro"
        guard sqlite3_open_v2(address, &connection, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else {
            throw Failure.unreadable(String(cString: sqlite3_errmsg(connection)))
        }

        // Dates are seconds since 2001, the same reference `Date` uses.
        let query = """
            SELECT LOWER(ZVALUESTRING), MAX(ZENDDATE), SUM(ZENDDATE - ZSTARTDATE) FROM ZOBJECT
            WHERE ZSTREAMNAME = '/app/usage' AND ZVALUESTRING != '' AND ZENDDATE > ZSTARTDATE
            GROUP BY LOWER(ZVALUESTRING)
            """
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(connection, query, -1, &statement, nil) == SQLITE_OK else {
            throw Failure.unreadable(String(cString: sqlite3_errmsg(connection)))
        }

        var uses: [String: RecentUse] = [:]
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let identifier = sqlite3_column_text(statement, 0) else { continue }
            uses[String(cString: identifier).lowercased()] = RecentUse(
                lastUsed: Date(timeIntervalSinceReferenceDate: sqlite3_column_double(statement, 1)),
                seconds: sqlite3_column_double(statement, 2))
        }
        return uses
    }
}
