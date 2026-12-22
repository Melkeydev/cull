import Foundation

/// A new review always starts with the selected app bundles alone. Even caches can hold user data.
public struct RemovalPlan: Identifiable, Sendable {
    public struct Item: Identifiable, Sendable {
        public let leftover: Leftover
        public let size: Int64
        public var isIncluded = false
        public var id: URL { leftover.url }
        public var isUserCache: Bool { !leftover.isSystem && leftover.category == "Caches" }

        public init(leftover: Leftover, size: Int64) {
            self.leftover = leftover
            self.size = size
        }
    }

    public struct Entry: Identifiable, Sendable {
        public let app: AppInfo
        public var items: [Item]
        public var id: URL { app.url }
        public var includedCount: Int { items.filter(\.isIncluded).count }

        public init(app: AppInfo, items: [Item]) {
            self.app = app
            self.items = items
        }
    }

    public let id = UUID()
    public var entries: [Entry]

    public init(entries: [Entry]) { self.entries = entries }

    public var userCaches: [Item] { entries.flatMap(\.items).filter(\.isUserCache) }
    public var includedCount: Int { entries.reduce(0) { $0 + $1.includedCount } }

    /// Preserve individual choices outside ~/Library/Caches.
    public mutating func setUserCachesIncluded(_ include: Bool) {
        for i in entries.indices {
            for j in entries[i].items.indices where entries[i].items[j].isUserCache {
                entries[i].items[j].isIncluded = include
            }
        }
    }

    public mutating func keepAllFiles() {
        for i in entries.indices {
            for j in entries[i].items.indices { entries[i].items[j].isIncluded = false }
        }
    }

    public var totalBytes: Int64 { requests.reduce(0) { $0 + $1.bytes } }
    public var needsPassword: Bool {
        entries.contains { $0.app.needsAdmin || $0.items.contains { $0.isIncluded && $0.leftover.isSystem } }
    }

    public var requests: [RemovalRequest] {
        entries.map { entry in
            let included = entry.items.filter(\.isIncluded)
            return RemovalRequest(
                app: entry.app.url, name: entry.app.name,
                bytes: entry.app.size + included.reduce(0) { $0 + $1.size }, leftovers: included.map(\.leftover.url))
        }
    }
}
