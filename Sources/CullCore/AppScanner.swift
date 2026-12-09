import Foundation

public struct AppScanner: Sendable {
    public static let defaultRoots = [URL.applicationDirectory, URL.homeDirectory.appending(path: "Applications")]

    /// Folders that hold user-removable apps. Apps may sit one folder deep (`/Applications/TeX/…`).
    public var roots: [URL]
    public var userLibrary: URL
    /// Optional recent use per lowercased bundle identifier, from `UsageHistory`.
    public var history: [String: RecentUse] = [:]

    public init(roots: [URL] = AppScanner.defaultRoots, userLibrary: URL = .libraryDirectory) {
        self.roots = roots
        self.userLibrary = userLibrary
    }

    public func scan(now: Date = .now) -> [AppInfo] {
        let running = RunningProcesses.bundlePaths()
        return roots.flatMap { bundles(in: $0, depth: 1) }.map { inspect($0, running: running, now: now) }
    }

    func bundles(in directory: URL, depth: Int) -> [URL] {
        let keys: Set<URLResourceKey> = [.isSymbolicLinkKey, .isDirectoryKey]
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return entries.flatMap { entry -> [URL] in
            guard let values = try? entry.resourceValues(forKeys: keys),
                  // Symlinked apps (Safari) live on the sealed system volume and cannot be removed.
                  values.isSymbolicLink != true, values.isDirectory == true
            else { return [] }
            if entry.pathExtension == "app" { return [entry] }
            return depth > 0 ? bundles(in: entry, depth: depth - 1) : []
        }
    }

    func inspect(_ url: URL, running: Set<String>, now: Date) -> AppInfo {
        let info = Bundle(url: url)?.infoDictionary
        let name = url.deletingPathExtension().lastPathComponent
        let bundleID = info?["CFBundleIdentifier"] as? String
        let spotlight = SpotlightFacts(for: url)
        let recent = bundleID.flatMap { history[$0.lowercased()] }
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
            size: spotlight.size ?? DiskSize.of(url),
            usage: .resolve(
                isRunning: running.contains(url.path),
                opened: [spotlight.lastUsed, recent?.lastUsed].compactMap { $0 }.max(),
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
}
