import CoreServices
import Foundation

/// Finds the apps that are the user's to remove, wherever they are kept, rather than looking in a
/// fixed list of folders to a fixed depth.
///
/// Two sources, joined. A walk of the Applications folders, all the way down, so nothing there is
/// missed when Spotlight is off or behind. And Spotlight, which knows every app bundle on every
/// indexed disk: in Downloads, on an external drive, anywhere. What Spotlight returns is then
/// narrowed to apps that stand on their own.
struct AppFinder: Sendable {
    struct Found: Sendable, Hashable {
        let url: URL
        /// Kept in an Applications folder, as opposed to wherever it was downloaded or built.
        let isInstalled: Bool
        /// Sits directly in a folder that was walked, not in a folder of its own below one.
        let isTopLevel: Bool
    }

    let roots: [URL]
    let searchesEverywhere: Bool
    /// The part of the disk that belongs to macOS itself, including the apps that come with it.
    static let system = "/System/"
    /// Folders that hold what apps keep for themselves. An app in one is part of another app.
    var libraries = FileManager.default.urls(for: .libraryDirectory, in: .allDomainsMask)

    func find() -> [Found] {
        // The walk and the Spotlight query do not depend on each other, so they run side by side.
        let sources = [true, false].concurrentMap { isWalk in
            isWalk ? roots.flatMap(walk) : searchesEverywhere ? Self.spotlightApps() : []
        }
        var seen: Set<String> = []
        let walked = sources[0].filter { seen.insert($0).inserted }.map { path in
            Found(url: URL(filePath: path), isInstalled: true, isTopLevel: isTopLevel(path))
        }
        return walked + sources[1].filter { seen.insert($0).inserted }.compactMap(standsAlone)
    }

    /// Every app under a folder, however deep, without going into hidden folders or into anything
    /// macOS treats as a single item (another app, an installer bundle).
    func walk(_ root: URL) -> [String] {
        let start = strdup(root.path)
        defer { free(start) }
        var starts = [start, nil]
        guard let tree = fts_open(&starts, FTS_PHYSICAL | FTS_NOCHDIR, nil) else { return [] }
        defer { fts_close(tree) }
        var found: [String] = []
        while let entry = fts_read(tree) {
            // Only real folders, on the way in. A symlinked app (Safari) points into the sealed
            // system volume and cannot be removed.
            guard Int32(entry.pointee.fts_info) == FTS_D, entry.pointee.fts_level > 0 else { continue }
            let path = String(cString: entry.pointee.fts_path)
            let name = path[path.index(after: path.lastIndex(of: "/") ?? path.startIndex)...]
            let isApp = name.lowercased().hasSuffix(".app")
            if isApp { found.append(path) }
            if isApp || name.hasPrefix(".") || (name.contains(".") && Self.isPackage(path)) {
                fts_set(tree, entry, FTS_SKIP)
            }
        }
        return found
    }

    /// Whether an app Spotlight knows about stands on its own: not part of another app, not a
    /// support file, not in the Trash, and on a disk it can be removed from.
    func standsAlone(_ path: String) -> Found? {
        // Hidden folders hold the Trash, caches and updaters' staging copies.
        guard !path.contains("/."), !path.hasPrefix(Self.system),
              !libraries.contains(where: { path.hasPrefix($0.path + "/") })
        else { return nil }
        let ancestors = path.split(separator: "/").dropLast()
        var folder = ""
        for name in ancestors {
            folder += "/" + name
            if name.contains("."), name.lowercased().hasSuffix(".app") || Self.isPackage(folder) { return nil }
        }
        // The file system is asked directly: Foundation reports the sealed system volume and the
        // data volume as one writable disk.
        var disk = statfs()
        var entry = stat()
        // A symlinked app (Safari) points into the sealed system volume and cannot be removed.
        guard lstat(path, &entry) == 0, entry.st_mode & S_IFMT == S_IFDIR, statfs(path, &disk) == 0,
              // The sealed system volume, a mounted disk image, a translocated copy.
              disk.f_flags & UInt32(MNT_RDONLY) == 0
        else { return nil }
        // A disk that carries its own copy of macOS is another Mac's, or a backup of this one.
        let mount = withUnsafePointer(to: &disk.f_mntonname) {
            String(cString: UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self))
        }
        if mount.hasPrefix("/Volumes/"),
           FileManager.default.fileExists(atPath: mount + "/System/Library/CoreServices/SystemVersion.plist") {
            return nil
        }
        let url = URL(filePath: path)
        return Found(url: url, isInstalled: ancestors.contains("Applications"), isTopLevel: isTopLevel(path))
    }

    private func isTopLevel(_ path: String) -> Bool {
        let parent = path[..<(path.lastIndex(of: "/") ?? path.endIndex)]
        return roots.contains { $0.path == parent }
    }

    private static func isPackage(_ path: String) -> Bool {
        (try? URL(filePath: path).resourceValues(forKeys: [.isPackageKey]).isPackage) == true
    }

    /// The path of every app bundle Spotlight has indexed on this Mac.
    static func spotlightApps() -> [String] {
        let wanted = "kMDItemContentTypeTree == 'com.apple.application-bundle'" as CFString
        guard let query = MDQueryCreate(kCFAllocatorDefault, wanted, nil, nil) else { return [] }
        MDQuerySetSearchScope(query, [kMDQueryScopeComputer] as CFArray, 0)
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return [] }
        return (0..<MDQueryGetResultCount(query)).compactMap { index in
            guard let result = MDQueryGetResultAtIndex(query, index) else { return nil }
            let item = Unmanaged<MDItem>.fromOpaque(result).takeUnretainedValue()
            return MDItemCopyAttribute(item, kMDItemPath) as? String
        }
    }
}
