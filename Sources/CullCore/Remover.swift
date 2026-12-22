import Foundation

/// The only paths this app will ever move to the Trash, checked again at the moment of removal.
public struct RemovalPolicy: Sendable {
    public var appRoots: [URL]
    public var userLibrary: URL
    public var systemLibrary: URL

    public init(
        appRoots: [URL] = AppScanner.defaultRoots,
        userLibrary: URL = .libraryDirectory,
        systemLibrary: URL = URL(filePath: "/Library")
    ) {
        self.appRoots = appRoots
        self.userLibrary = userLibrary
        self.systemLibrary = systemLibrary
    }

    /// An `.app` at most one folder below an app root, and not inside another bundle.
    public func permitsApp(_ url: URL) -> Bool {
        let url = url.standardizedFileURL
        guard url.pathExtension == "app" else { return false }
        return appRoots.contains { root in
            guard let below = Self.components(of: url, below: root) else { return false }
            return below.count <= 2 && !below.dropLast().contains { $0.hasSuffix(".app") }
        }
    }

    /// A direct child of one of the Library folders the leftover finder searches. Never a folder itself.
    public func permitsLeftover(_ url: URL) -> Bool {
        let url = url.standardizedFileURL
        let libraries = [(userLibrary, LeftoverFinder.userDirectories), (systemLibrary, LeftoverFinder.systemDirectories)]
        return libraries.contains { library, directories in
            guard let below = Self.components(of: url, below: library), below.count >= 2 else { return false }
            guard !CullBuild.protectedNames.contains(Matcher.stem(url.lastPathComponent.lowercased())) else { return false }
            return directories.contains(below.dropLast().joined(separator: "/"))
                && !directories.contains(below.joined(separator: "/"))
        }
    }

    private static func components(of url: URL, below root: URL) -> [String]? {
        let prefix = root.standardizedFileURL.path + "/"
        guard url.path.hasPrefix(prefix) else { return nil }
        return url.path.dropFirst(prefix.count).split(separator: "/").map(String.init)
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

    /// Apps go first. An app's leftovers are touched only once its bundle is really gone, so a
    /// cancelled password prompt never leaves an app installed with its data deleted.
    public func remove(_ requests: [RemovalRequest]) async -> RemovalReport {
        var report = RemovalReport()
        var locations: [URL: URL] = [:]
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
        await trash(bundles, into: &report, locations: &locations)

        let gone = Set(report.removed)
        var leftovers: [URL] = []
        for url in requests.filter({ gone.contains($0.app) }).flatMap(\.leftovers) where !leftovers.contains(url) {
            if policy.permitsLeftover(url) {
                leftovers.append(url)
            } else {
                report.failed[url] = "Outside the Library folders Cull cleans."
            }
        }
        await trash(leftovers, into: &report, locations: &locations)

        var claimed: Set<URL> = []
        for request in requests {
            guard let bundle = locations[request.app] else { continue }
            let files = request.leftovers.filter { claimed.insert($0).inserted }.compactMap { url in
                locations[url].map { Receipt.Item(original: url, trashed: $0) }
            }
            report.receipts.append(Receipt(
                appName: request.name, bytes: request.bytes,
                items: [Receipt.Item(original: request.app, trashed: bundle)] + files))
        }
        return report
    }

    /// Puts a removed app and its files back. Every destination is checked against the same
    /// policy as removal, so an edited receipt cannot move things to arbitrary places.
    public func restore(_ receipt: Receipt) async -> [URL: String] {
        var failures: [URL: String] = [:]
        var items: [Receipt.Item] = []
        for (index, item) in receipt.items.enumerated() {
            let permitted = index == 0 ? policy.permitsApp(item.original) : policy.permitsLeftover(item.original)
            let inTrash = item.trashed.pathComponents.contains { $0 == ".Trash" || $0 == ".Trashes" }
            if permitted && inTrash {
                items.append(item)
            } else {
                failures[item.original] = "Not somewhere Cull restores to."
            }
        }
        guard items.first?.original == receipt.items.first?.original else { return failures }
        return failures.merging(await trasher.putBack(items)) { _, new in new }
    }

    private func trash(_ urls: [URL], into report: inout RemovalReport, locations: inout [URL: URL]) async {
        guard !urls.isEmpty else { return }
        let outcome = await trasher.trash(urls)
        report.removed += urls.filter { outcome.failed[$0] == nil }
        report.failed.merge(outcome.failed) { _, new in new }
        locations.merge(outcome.locations) { _, new in new }
    }
}
