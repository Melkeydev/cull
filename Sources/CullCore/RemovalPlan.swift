import Foundation

/// A path can be reused during review or in the Trash. Creation time helps catch reused inodes.
struct FileIdentity: Codable, Sendable, Hashable {
    private let device: dev_t
    private let inode: ino_t
    private let birthSeconds: time_t
    private let birthNanoseconds: Int

    init?(_ url: URL) {
        var info = stat()
        guard url.isFileURL, url.host?.isEmpty != false, !url.path.contains("\0"),
              lstat(url.path, &info) == 0, info.st_mode & S_IFMT != S_IFLNK else { return nil }
        device = info.st_dev
        inode = info.st_ino
        birthSeconds = info.st_birthtimespec.tv_sec
        birthNanoseconds = info.st_birthtimespec.tv_nsec
    }

    /// Permission errors and dangling links do not make a destination free.
    static func isAbsent(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) != 0 && errno == ENOENT
    }
}

/// Start with the selected apps and their matches. Review can exclude any related path.
public struct RemovalPlan: Identifiable, Sendable {
    public struct Item: Identifiable, Sendable {
        fileprivate let identity: FileIdentity?
        public let leftover: Leftover
        public let size: Int64
        public var isIncluded = true
        public var id: URL { leftover.url }
        public var isUserCache: Bool { !leftover.isSystem && leftover.category == "Caches" }

        public init(leftover: Leftover, size: Int64) {
            identity = FileIdentity(leftover.url)
            self.leftover = leftover
            self.size = size
        }
    }

    public struct Entry: Identifiable, Sendable {
        fileprivate let identity: FileIdentity?
        public let app: AppInfo
        public var items: [Item]
        public var id: URL { app.url }
        public var includedCount: Int { items.filter(\.isIncluded).count }

        public init(app: AppInfo, items: [Item]) {
            identity = FileIdentity(app.url)
            self.app = app
            self.items = items
        }
    }

    public let id = UUID()
    public var entries: [Entry]

    public init(entries: [Entry]) { self.entries = entries }

    /// Use the full inventory to exclude shared files, even for a one-copy preview.
    public static func review(_ targets: [AppInfo], installed: [AppInfo], policy: RemovalPolicy) -> Self {
        let finder = LeftoverFinder(userLibrary: policy.userLibrary, systemLibrary: policy.systemLibrary)
        let leftovers = finder.find(for: targets, installed: installed)
        let measured = targets.measuringSizes()
        let found = targets.map { leftovers[$0.url] ?? [] }
        var sizes = DiskSize.of(found.flatMap { $0.map(\.url) })[...]
        let entries = zip(measured, found).map { app, items in
            defer { sizes = sizes.dropFirst(items.count) }
            return Entry(app: app, items: zip(items, sizes).map { Item(leftover: $0, size: $1) })
        }
        return Self(entries: entries)
    }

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

    public mutating func setAllFilesIncluded(_ include: Bool) {
        for i in entries.indices {
            for j in entries[i].items.indices { entries[i].items[j].isIncluded = include }
        }
    }

    /// Before a move, check for replaced bundles and new copies that need the data.
    /// Rechecking can only veto a move. Never add a freshly discovered file to a user's plan.
    public func stillMatches(_ installed: [AppInfo], finder: LeftoverFinder = LeftoverFinder()) -> Bool {
        guard !entries.isEmpty else { return false }
        for entry in entries {
            guard let current = installed.first(where: { $0.url == entry.id }),
                  current.usage != .running, current.bundleID == entry.app.bundleID,
                  current.version == entry.app.version, let identity = entry.identity,
                  FileIdentity(entry.id) == identity, AppInspection.metadataMatches(entry.app) else { return false }
        }
        return filesMatch(installed, finder: finder)
    }

    /// Finder may have waited at a password prompt. Check ownership again after the apps move.
    public func canMoveFiles(afterRemovingApps installed: [AppInfo], finder: LeftoverFinder = LeftoverFinder()) -> Bool {
        guard entries.allSatisfy({ FileIdentity.isAbsent($0.id) }) else { return false }
        return filesMatch(installed, finder: finder)
    }

    private func filesMatch(_ installed: [AppInfo], finder: LeftoverFinder) -> Bool {
        if includedCount == 0 { return true }
        let found = finder.find(for: entries.map(\.app), installed: installed)
        return entries.allSatisfy { entry in
            let matches = Set(found[entry.id] ?? [])
            return entry.items.allSatisfy { item in
                if !item.isIncluded { return true }
                guard let identity = item.identity, matches.contains(item.leftover) else { return false }
                return FileIdentity(item.id) == identity
            }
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
