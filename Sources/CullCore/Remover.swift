import Foundation

/// The only paths this app will ever move to the Trash, checked again at the moment of removal.
public struct RemovalPolicy: Sendable {
    public var appRoots: [URL]
    public var userLibrary: URL
    public var systemLibrary: URL
    public var userTrash: URL

    public init(
        appRoots: [URL] = AppScanner.defaultRoots,
        userLibrary: URL = .libraryDirectory,
        systemLibrary: URL = URL(filePath: "/Library"),
        userTrash: URL = URL.homeDirectory.appending(path: ".Trash")
    ) {
        self.appRoots = appRoots
        self.userLibrary = userLibrary
        self.systemLibrary = systemLibrary
        self.userTrash = userTrash
    }

    /// An `.app` at most one folder below an app root, and not inside another bundle.
    public func permitsApp(_ url: URL) -> Bool {
        guard url.pathExtension == "app" else { return false }
        return appRoots.contains { root in
            guard let below = Self.components(of: url, below: root) else { return false }
            return below.count <= 2 && !below.dropLast().contains { $0.lowercased().hasSuffix(".app") }
        }
    }

    /// A direct child of one of the Library folders the leftover finder searches. Never a folder itself.
    public func permitsLeftover(_ url: URL) -> Bool {
        let libraries = [(userLibrary, LeftoverFinder.userDirectories), (systemLibrary, LeftoverFinder.systemDirectories)]
        return libraries.contains { library, directories in
            guard let below = Self.components(of: url, below: library), below.count >= 2 else { return false }
            guard !CullBuild.protectedNames.contains(Matcher.stem(url.lastPathComponent.lowercased())) else { return false }
            return directories.contains(below.dropLast().joined(separator: "/"))
                && !directories.contains { $0.caseInsensitiveCompare(below.joined(separator: "/")) == .orderedSame }
        }
    }

    /// A receipt must name an item directly in this user's Trash, including per-volume Trash.
    func permitsTrashItem(_ url: URL) -> Bool {
        if let below = Self.components(of: url, below: userTrash) { return below.count == 1 }
        guard let below = Self.components(of: url, below: URL(filePath: "/Volumes")) else { return false }
        return below.count == 4 && below[1] == ".Trashes" && below[2] == String(getuid())
    }

    /// Inspect the actual path before handing it to Finder. Standardising first can hide a
    /// link followed by "..". Start at the configured root so macOS aliases like /var work.
    static func components(of url: URL, below root: URL) -> [String]? {
        let prefix = root.path + "/"
        guard url.isFileURL, url.host?.isEmpty != false, url.path.hasPrefix(prefix),
              !url.path.contains("\0"), root.resolvingSymlinksInPath().path == root.path,
              isNotLink(root.path) else { return nil }
        let parts = url.path.dropFirst(prefix.count).split(separator: "/").map(String.init)
        var path = root.path
        for part in parts {
            path += "/" + part
            guard part != ".", part != "..", isNotLink(path) else { return nil }
        }
        return parts
    }

    private static func isNotLink(_ path: String) -> Bool {
        var entry = stat()
        // A destination may legitimately be absent during Undo.
        if lstat(path, &entry) != 0 { return errno == ENOENT }
        return entry.st_mode & S_IFMT != S_IFLNK
    }
}

public struct TrashOutcome: Sendable {
    /// Where each moved item now sits in the Trash, when that is known.
    public var locations: [URL: URL] = [:]
    /// A reason for each item that is still in place.
    public var failed: [URL: String] = [:]

    public init(locations: [URL: URL] = [:], failed: [URL: String] = [:]) {
        self.locations = locations
        self.failed = failed
    }
}

public protocol Trasher: Sendable {
    /// Moves every URL to the Trash.
    func trash(_ urls: [URL]) async -> TrashOutcome
    /// Moves items from the Trash back where they came from. Returns a reason, keyed by the
    /// original location, for each one that could not be put back.
    func putBack(_ items: [Receipt.Item]) async -> [URL: String]
}

public struct RemovalRequest: Sendable {
    public let app: URL
    public let name: String
    public let bytes: Int64
    public let leftovers: [URL]

    public init(app: URL, name: String = "", bytes: Int64 = 0, leftovers: [URL]) {
        self.app = app
        self.name = name
        self.bytes = bytes
        self.leftovers = leftovers
    }
}

public struct RemovalReport: Sendable {
    public var removed: [URL] = []
    public var failed: [URL: String] = [:]
    /// One per removed app whose place in the Trash is known, so the removal can be undone.
    public var receipts: [Receipt] = []
}

public struct Remover: Sendable {
    let policy: RemovalPolicy
    let trasher: any Trasher
    let runningBundles: @Sendable () -> Set<String>

    public init(
        policy: RemovalPolicy = RemovalPolicy(),
        trasher: any Trasher = SystemTrasher(),
        runningBundles: @escaping @Sendable () -> Set<String> = RunningProcesses.bundlePaths
    ) {
        self.policy = policy
        self.trasher = trasher
        self.runningBundles = runningBundles
    }

    /// Shared data appears under just one app in the review. If any selected bundle stays
    /// behind, keep all the related files, including those listed under another copy.
    public func remove(
        _ requests: [RemovalRequest], recheckFiles: @Sendable () async -> Bool = { true }
    ) async -> RemovalReport {
        var report = RemovalReport()
        let running = runningBundles()

        var bundles: [URL] = []
        for request in requests {
            if !policy.permitsApp(request.app) {
                report.failed[request.app] = "Not in a folder Cull removes apps from."
            } else if CullBuild.ownsApp(at: request.app, identifier: Bundle(url: request.app)?.bundleIdentifier) {
                report.failed[request.app] = "Cull cannot remove itself or Cull Preview."
            } else if running.contains(request.app.path) {
                report.failed[request.app] = "Still running. Quit it first."
            } else {
                bundles.append(request.app)
            }
        }
        let movedBundles = await trash(bundles, into: &report)

        var movedFiles: [URL: Receipt.Item] = [:]
        if report.failed.isEmpty {
            var seen: Set<URL> = []
            var leftovers: [URL] = []
            for url in requests.flatMap(\.leftovers) where seen.insert(url).inserted {
                if policy.permitsLeftover(url) {
                    leftovers.append(url)
                } else {
                    report.failed[url] = "Outside the Library folders Cull cleans."
                }
            }
            if !leftovers.isEmpty {
                if await recheckFiles() {
                    movedFiles = await trash(leftovers, into: &report)
                } else {
                    for url in leftovers {
                        report.failed[url] = "Kept because an app or file changed during removal."
                    }
                }
            }
        } else if requests.contains(where: { !$0.leftovers.isEmpty }),
                  let app = requests.first(where: { report.failed[$0.app] != nil })?.app {
            report.failed[app, default: ""] += " Cull kept all related files in case another app needs them."
        }

        for request in requests {
            guard let bundle = movedBundles[request.app] else { continue }
            let files = request.leftovers.compactMap { movedFiles.removeValue(forKey: $0) }
            let items = [bundle] + files
            // Only a complete move accounts for all bytes in the review.
            let bytes = files.count == request.leftovers.count
                ? request.bytes : DiskSize.of(items.map(\.trashed)).reduce(0, +)
            report.receipts.append(Receipt(appName: request.name, bytes: bytes, items: items))
        }
        return report
    }

    /// Puts a removed app and its files back. Every destination is checked against the same
    /// policy as removal, so an edited receipt cannot move things to arbitrary places.
    public func restore(_ receipt: Receipt) async -> [URL: String] {
        var failures: [URL: String] = [:]
        var items: [Receipt.Item] = []
        let manual = receipt.requiresManualRestore
        for (index, item) in receipt.items.enumerated() {
            let permitted = index == 0 ? policy.permitsApp(item.original) : policy.permitsLeftover(item.original)
            if manual {
                failures[item.original] = "Check this older removal in Finder before putting it back."
            } else if index > 0 && items.isEmpty {
                failures[item.original] = "Left in the Trash because the app couldn’t be put back."
            } else if !permitted || !policy.permitsTrashItem(item.trashed) {
                failures[item.original] = "Not somewhere Cull restores to."
            } else if !item.matches(item.trashed) {
                failures[item.original] = "Cull couldn’t verify the original item in the Trash."
            } else if !FileIdentity.isAbsent(item.original) {
                failures[item.original] = "Something else is already there."
            } else {
                items.append(item)
            }
        }
        guard !items.isEmpty else { return failures }
        failures.merge(await trasher.putBack(items)) { _, new in new }
        for item in items where failures[item.original] == nil {
            if !item.matches(item.original) || !FileIdentity.isAbsent(item.trashed) {
                failures[item.original] = "Couldn’t confirm the restore. Check Finder."
            }
        }
        return failures
    }

    /// Silence from Finder doesn't prove the move succeeded. Check both ends before
    /// including an item in Undo or moving data that might still be in use.
    private func trash(_ urls: [URL], into report: inout RemovalReport) async -> [URL: Receipt.Item] {
        // Finder can return the destinations in a different order. Record the sources first.
        var sources: [(URL, FileIdentity)] = []
        for url in urls {
            if let identity = FileIdentity(url) {
                sources.append((url, identity))
            } else {
                report.failed[url] = "Couldn’t verify the item to move. Check Finder."
            }
        }
        guard !sources.isEmpty else { return [:] }
        var moved: [URL: Receipt.Item] = [:]
        let outcome = await trasher.trash(sources.map(\.0))
        for (url, identity) in sources {
            if let reason = outcome.failed[url] {
                report.failed[url] = reason
            } else if let destination = outcome.locations[url], policy.permitsTrashItem(destination),
                      FileIdentity.isAbsent(url),
                      let item = Receipt.Item(original: url, trashed: destination, matching: identity) {
                report.removed.append(url)
                moved[url] = item
            } else {
                report.failed[url] = "Couldn’t confirm the move to the Trash. Check Finder."
            }
        }
        return moved
    }
}
