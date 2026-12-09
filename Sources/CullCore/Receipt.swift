import Foundation

/// The record of one removed app: everything that moved, and where each piece sits in the Trash.
/// It is what makes a removal undoable for as long as the Trash is not emptied.
public struct Receipt: Codable, Identifiable, Sendable, Hashable {
    public struct Item: Codable, Sendable, Hashable {
        public let original: URL
        public let trashed: URL

        public init(original: URL, trashed: URL) {
            self.original = original
            self.trashed = trashed
        }
    }

    public let id: UUID
    public let date: Date
    public let appName: String
    public let bytes: Int64
    /// The app bundle first, then its leftover files.
    public let items: [Item]

    public init(id: UUID = UUID(), date: Date = .now, appName: String, bytes: Int64, items: [Item]) {
        self.id = id
        self.date = date
        self.appName = appName
        self.bytes = bytes
        self.items = items
    }

    /// True while the bundle is still in the Trash and nothing has taken its old place.
    public var canRestore: Bool {
        guard let bundle = items.first else { return false }
        return Self.exists(bundle.trashed) && !Self.exists(bundle.original)
    }

    static func exists(_ url: URL) -> Bool {
        (try? url.checkResourceIsReachable()) == true
    }
}

public struct ReceiptStore: Sendable {
    public let file: URL

    public init(file: URL = .applicationSupportDirectory.appending(path: "Cull/receipts.json")) {
        self.file = file
    }

    public func load() -> [Receipt] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([Receipt].self, from: data)) ?? []
    }

    public func save(_ receipts: [Receipt]) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(receipts).write(to: file, options: .atomic)
    }
}
