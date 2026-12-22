import Foundation

/// One choice protects every copy of an app, including updates and moves.
/// Apps without an identifier remain separate even if their display names match.
public struct KeptApps: Sendable, Equatable {
    private var keys: Set<String>

    public init(_ storedKeys: [String] = []) {
        keys = Set(storedKeys)
    }

    public var storedKeys: [String] { keys.sorted() }

    public func contains(_ app: AppInfo) -> Bool {
        !keys.isEmpty && keys.contains(Self.key(for: app))
    }

    public mutating func set(_ kept: Bool, for app: AppInfo) {
        let key = Self.key(for: app)
        if kept { keys.insert(key) } else { keys.remove(key) }
    }

    private static func key(for app: AppInfo) -> String {
        if let id = app.bundleID, !id.isEmpty { return "id:" + id.lowercased() }
        return "path:" + app.url.standardizedFileURL.path
    }
}
