import Foundation

public struct AppScanner: Sendable {
    /// The folders macOS itself keeps apps in: the one shared by every user, and this user's own.
    public static let defaultRoots = FileManager.default.urls(
        for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])

    /// Folders searched all the way down, whether or not Spotlight has indexed them.
    public var roots: [URL]
    /// Also ask Spotlight for apps kept anywhere else: Downloads, another disk, a folder of your own.
    public var searchesEverywhere: Bool
    public var userLibrary: URL
    /// Optional recent use per lowercased bundle identifier, from `UsageHistory`.
    public var history: [String: RecentUse] = [:]

    /// Finds apps wherever they are on this Mac.
    public init(userLibrary: URL = .libraryDirectory) {
        self.init(roots: AppScanner.defaultRoots, userLibrary: userLibrary)
        searchesEverywhere = true
    }

    /// Looks only in the folders given.
    public init(roots: [URL], userLibrary: URL = .libraryDirectory) {
        self.roots = roots
        self.userLibrary = userLibrary
        searchesEverywhere = false
    }

    public func scan(now: Date = .now) -> [AppInfo] {
        let running = RunningProcesses.bundlePaths()
        let found = AppFinder(roots: roots, searchesEverywhere: searchesEverywhere).find()
        // Each app is looked at on its own, so they are looked at side by side.
        return found.concurrentMap { inspect($0, running: running, now: now) }.compactMap { $0 }
    }

    /// Everything known about one app, or nil when it turns out not to be an app in its own right.
    func inspect(_ found: AppFinder.Found, running: Set<String>, now: Date) -> AppInfo? {
        let url = found.url
        let info = Bundle(url: url)?.infoDictionary
        // A program that never shows itself (an updater, a crash reporter) belongs to the app it
        // was filed beside, unless it was put straight into an Applications folder.
        if !found.isTopLevel, Self.isSet(info?["LSBackgroundOnly"]) { return nil }
        let name = url.deletingPathExtension().lastPathComponent
        let bundleID = info?["CFBundleIdentifier"] as? String
        let spotlight = SpotlightFacts(for: url)
        let recent = bundleID.flatMap { history[$0.lowercased()] }
        let opened = [spotlight.lastUsed, recent?.lastUsed].compactMap { $0 }.max()
        // A shared Screen Time record doesn't prove a specific download or build was opened.
        if !found.isInstalled, spotlight.lastUsed == nil, !running.contains(url.path) { return nil }
        let size = spotlight.size ?? DiskSize.of(url)
        // Some updaters leave an empty .app directory after removing an edition.
        if bundleID == nil && size == 0 { return nil }
        let dates = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey, .contentModificationDateKey])
        // A macOS upgrade resets every app's "date added", so the bundle's own modification date
        // (when it was installed or last updated) wins when it is older.
        let installed = [spotlight.dateAdded ?? dates?.addedToDirectoryDate, dates?.contentModificationDate]
            .compactMap { $0 }.min()
        return AppInfo(
            url: url,
            name: name,
            bundleName: info?["CFBundleName"] as? String,
            bundleID: bundleID,
            version: info?["CFBundleShortVersionString"] as? String,
            size: size,
            usage: .resolve(
                isRunning: running.contains(url.path),
                opened: opened,
                activity: Activity.newestWrite(bundleID: bundleID, name: name, library: userLibrary),
                now: now),
            installed: installed,
            isAppStore: FileManager.default.fileExists(atPath: url.appending(path: "Contents/_MASReceipt/receipt").path),
            // Only another owner's bundle needs a password. Bundles this user owns but macOS will not
            // let other apps move are handed to Finder without one.
            needsAdmin: (try? FileManager.default.attributesOfItem(atPath: url.path)[.ownerAccountID] as? NSNumber)
                .map { $0.uint32Value != getuid() } ?? false,
            recentUse: recent?.seconds)
    }

    /// A yes in an Info.plist, which may be written as a boolean, a number or a word.
    private static func isSet(_ value: Any?) -> Bool {
        (value as? NSNumber)?.boolValue ?? ["1", "yes", "true"].contains((value as? String)?.lowercased() ?? "")
    }
}
