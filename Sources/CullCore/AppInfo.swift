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
    public let size: Int64
    public let usage: Usage
    /// When the bundle arrived on this Mac, as far as the file system can tell.
    public let installed: Date?
    public let isAppStore: Bool
    /// The bundle belongs to another account, so Finder asks for an administrator password to move it.
    public let needsAdmin: Bool
    /// Time spent in the app lately, when usage history is switched on and has a record of it.
    public let recentUse: TimeInterval?

    public var id: URL { url }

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

    /// When the app went idle: its last use, or the day it was installed if it was never used.
    public var idleSince: Date {
        switch usage {
        case .running: .distantFuture
        case .opened(let date), .activity(let date): date
        case .never: installed ?? .distantPast
        }
    }

    public func idleDays(now: Date = .now) -> Int {
        max(0, Int(now.timeIntervalSince(idleSince) / 86_400))
    }
}
