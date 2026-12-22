import Foundation

/// The record of one removed app: everything that moved, and where each piece sits in the Trash.
/// It is what makes a removal undoable for as long as the Trash is not emptied.
public struct Receipt: Codable, Identifiable, Sendable, Hashable {
    public struct Item: Codable, Sendable, Hashable {
        public let original: URL
        public let trashed: URL
        // Older JSON has paths alone. Never infer a missing identity when decoding it.
        let identity: FileIdentity?

        public init(original: URL, trashed: URL) {
            self.original = original
            self.trashed = trashed
            identity = FileIdentity(trashed)
        }

        init?(original: URL, trashed: URL, matching source: FileIdentity) {
            self.init(original: original, trashed: trashed)
            guard identity == source else { return nil }
        }

        func matches(_ url: URL) -> Bool {
            guard let identity else { return false }
            return FileIdentity(url) == identity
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

    /// Path-only receipts stay visible for a manual check in Finder.
    public var requiresManualRestore: Bool { items.contains { $0.identity == nil } }

    /// List a removal while its bundle can still be put back, automatically or in Finder.
    public var canRestore: Bool {
        guard let bundle = items.first, FileIdentity.isAbsent(bundle.original),
              let current = FileIdentity(bundle.trashed) else { return false }
        return bundle.identity == nil || bundle.identity == current
    }
}

public struct ReceiptStore: Sendable {
    public let file: URL

    public init(file: URL = CullBuild.current.support.appending(path: "receipts.json")) {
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
