import Foundation

/// The best evidence we have of when an app was last used, strongest first.
public enum Usage: Sendable, Hashable {
    /// A process is executing from inside the bundle right now.
    case running
    /// Spotlight's "last opened" date. Missing for many apps, and not updated by login-item launches.
    case opened(Date)
    /// No (or an older) open record, but the app wrote to its own state files at this time.
    case activity(Date)
    /// No record of the app ever being opened or writing anything.
    case never

    public static func resolve(isRunning: Bool, opened: Date?, activity: Date?, now: Date = .now) -> Usage {
        if isRunning { return .running }
        let opened = opened.flatMap { $0 <= now ? $0 : nil }
        let activity = activity.flatMap { $0 <= now ? $0 : nil }
        switch (opened, activity) {
        case let (opened?, activity?): return activity > opened ? .activity(activity) : .opened(opened)
        case let (opened?, nil): return .opened(opened)
        case let (nil, activity?): return .activity(activity)
        case (nil, nil): return .never
        }
    }
}

public struct AppInfo: Identifiable, Sendable, Hashable {
    public let url: URL
    /// File name without `.app`.
    public let name: String
    /// `CFBundleName`, when the bundle declares one.
    public let bundleName: String?
    public let bundleID: String?
    public let version: String?
    public private(set) var size: Int64
    /// A missing Spotlight value isn't a zero-byte app. Cached sizes are only for display.
    package enum SizeState: Sendable { case known, pending, cached, unavailable }
    package private(set) var sizeState: SizeState = .known
    public var isSizePending: Bool { sizeState == .pending }
    public var hasSize: Bool { sizeState == .known || sizeState == .cached }
    public let usage: Usage
    /// When the bundle arrived on this Mac, as far as the file system can tell.
    public let installed: Date?
    public let isAppStore: Bool
    /// The bundle belongs to another account, so Finder asks for an administrator password to move it.
    public let needsAdmin: Bool
    /// Time spent in the app lately, when usage history is switched on and has a record of it.
    public let recentUse: TimeInterval?

    public var id: URL { url }

    package func withSize(_ bytes: Int64, source: SizeState = .known) -> Self {
        var result = self
        result.size = bytes
        result.sizeState = source
        return result
    }

    /// A background measurement can finish while Review is being prepared.
    package func matchesMetadata(of other: Self) -> Bool {
        withSize(other.size, source: other.sizeState) == other
    }

    package func measuringIfNeeded() -> Self {
        sizeState == .known ? self : withSize(DiskSize.of(url))
    }

    fileprivate func combining(_ copies: [Self]) -> Self {
        let state: SizeState
        if copies.contains(where: \.isSizePending) { state = .pending }
        else if copies.contains(where: { !$0.hasSize }) { state = .unavailable }
        else if copies.contains(where: { $0.sizeState == .cached }) { state = .cached }
        else { state = .known }
        return withSize(copies.reduce(0) { $0 + $1.size }, source: state)
    }

    public init(
        url: URL, name: String, bundleName: String? = nil, bundleID: String?, version: String? = nil,
        size: Int64 = 0, usage: Usage = .never, installed: Date? = nil,
        isAppStore: Bool = false, needsAdmin: Bool = false, recentUse: TimeInterval? = nil
    ) {
        self.url = url
        self.name = name
        self.bundleName = bundleName
        self.bundleID = bundleID
        self.version = version
        self.size = size
        self.usage = usage
        self.installed = installed
        self.isAppStore = isAppStore
        self.needsAdmin = needsAdmin
        self.recentUse = recentUse
    }

    /// Without a use record, count from installation. An unknown age is never evidence of disuse.
    public var idleSince: Date {
        switch usage {
        case .running: .distantFuture
        case .opened(let date), .activity(let date): date
        case .never: installed ?? .distantFuture
        }
    }

    public func idleDays(now: Date = .now) -> Int {
        max(0, Int(now.timeIntervalSince(idleSince) / 86_400))
    }
}

extension Array where Element == AppInfo {
    /// For a filtered query, measure only the copies that contribute to the result.
    package func measuringSizes() -> [AppInfo] {
        concurrentMap { $0.measuringIfNeeded() }
    }
}

/// One icon per app. A summary is for display only. Removal always uses the original paths.
public struct AppInventory: Sendable {
    public let apps: [AppInfo]
    public let copies: [URL: [AppInfo]]
    public var historyCount: Int { apps.filter { $0.recentUse != nil }.count }

    public init(_ installed: [AppInfo]) {
        // A name or icon alone can't tell us whether two apps are related.
        let groups = Dictionary(grouping: installed) { $0.bundleID?.lowercased() ?? "" }
        var seen: Set<String> = []
        var copies: [URL: [AppInfo]] = [:]
        apps = installed.compactMap { app in
            guard let id = app.bundleID?.lowercased(), !id.isEmpty, let group = groups[id], group.count > 1 else { return app }
            guard seen.insert(id).inserted else { return nil }
            // A running or recently used copy keeps the whole app out of the unused list.
            let ordered = group.sorted {
                if ($0.usage == .running) != ($1.usage == .running) { return $0.usage == .running }
                if $0.idleSince != $1.idleSince { return $0.idleSince > $1.idleSince }
                if $0.name.count != $1.name.count { return $0.name.count < $1.name.count }
                return $0.url.path < $1.url.path
            }
            let summary = ordered[0].combining(ordered)
            copies[summary.id] = ordered
            return summary
        }
        self.copies = copies
    }
}

extension AppInventory {
    /// A group keeps the latest use of any copy. Only count bytes for copies that could move.
    public func suggestions(eligible: Set<URL>) -> [AppInfo] {
        apps.compactMap { app in
            guard let group = copies[app.id] else { return eligible.contains(app.id) ? app : nil }
            let choices = group.filter { eligible.contains($0.id) }
            guard !choices.isEmpty else { return nil }
            return app.combining(choices)
        }
    }

    /// Search the whole inventory. A match on any copy still returns a single group.
    public func matching(_ query: String) -> [AppInfo] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return apps }
        return apps.filter { summary in
            (copies[summary.id] ?? [summary]).contains { app in
                [app.name, app.url.lastPathComponent, app.bundleName, app.bundleID]
                    .compactMap { $0 }.contains { $0.localizedStandardContains(text) }
            }
        }
    }
}
