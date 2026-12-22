import Foundation

public struct Leftover: Identifiable, Sendable, Hashable {
    public let url: URL
    /// The Library folder it was found in, e.g. "Preferences".
    public let category: String
    public let isSystem: Bool
    public var id: URL { url }

    public init(url: URL, category: String, isSystem: Bool) {
        self.url = url
        self.category = category
        self.isSystem = isSystem
    }
}

/// Finds the files an app leaves in the Library folders.
///
/// Matching is deliberately strict: an entry is claimed only when its name *is* the app's bundle
/// identifier or name, or extends the identifier at a dot (`com.acme.app.helper`). Nothing is
/// matched by substring, and anything another installed app could own is left alone.
public struct LeftoverFinder: Sendable {
    public static let userDirectories = [
        "Application Scripts", "Application Support", "Caches", "Containers", "Cookies",
        "Group Containers", "HTTPStorages", "LaunchAgents", "Logs", "Preferences",
        "Preferences/ByHost", "Saved Application State", "WebKit",
    ]
    public static let systemDirectories = [
        "Application Support", "Caches", "LaunchAgents", "LaunchDaemons", "Logs",
        "Preferences", "PrivilegedHelperTools",
    ]

    // A nested category such as Preferences/ByHost is never an app's own folder.
    private static let categories = Set((userDirectories + systemDirectories).map { $0.lowercased() })

    public let userLibrary: URL
    public let systemLibrary: URL

    public init(userLibrary: URL = .libraryDirectory, systemLibrary: URL = URL(filePath: "/Library")) {
        self.userLibrary = userLibrary
        self.systemLibrary = systemLibrary
    }

    /// Leftovers for each target, keyed by app URL. `installed` is every app on the machine; apps
    /// in it that are not targets keep whatever they share with a target.
    public func find(for targets: [AppInfo], installed: [AppInfo]) -> [URL: [Leftover]] {
        let targetURLs = Set(targets.map(\.url))
        let staying = installed.filter { !targetURLs.contains($0.url) }
        let stayingIDs = Set(staying.compactMap { $0.bundleID?.lowercased() })
        let matchers = targets.compactMap { app -> Matcher? in
            // Another installed copy shares all of this app's data, even under a different name.
            if let id = app.bundleID?.lowercased(), stayingIDs.contains(id) { return nil }
            return Matcher(app: app)
        }
        guard !matchers.isEmpty else { return [:] }

        // One app's display name can be another's identifier. Check the actual match against
        // both, including helpers and other extensions of an identifier that stays installed.
        let names = staying.flatMap { [$0.name, $0.bundleName] }.compactMap { $0?.lowercased() }
        let reserved = stayingIDs.union(names)
        let prefixes = stayingIDs.compactMap(Matcher.identifierPrefix)
        func isShared(_ name: String) -> Bool {
            reserved.contains(name) || reserved.contains(Matcher.stem(name)) || prefixes.contains { name.hasPrefix($0) }
        }

        var found: [URL: [Leftover]] = [:]
        var claimed: Set<URL> = []
        let libraries = [(userLibrary, Self.userDirectories, false), (systemLibrary, Self.systemDirectories, true)]
        for (library, directories, isSystem) in libraries {
            for directory in directories {
                let directoryURL = library.appending(path: directory)
                guard RemovalPolicy.components(of: directoryURL, below: library) != nil else { continue }
                let entries = (try? FileManager.default.contentsOfDirectory(atPath: directoryURL.path)) ?? []
                for entry in entries {
                    guard let owner = matchers.first(where: { $0.claims(entry, in: directory) }) else { continue }
                    let path = "\(directory)/\(entry)".lowercased()
                    guard !Self.categories.contains(path), !isShared(entry.lowercased()) else { continue }
                    // Group and team prefixes can hide an identifier shared with a parent app.
                    if directory == "Group Containers", let id = owner.id, isShared(id) { continue }
                    let url = directoryURL.appending(path: entry)
                    guard RemovalPolicy.components(of: url, below: library) != nil, claimed.insert(url).inserted else { continue }
                    found[owner.app.url, default: []].append(Leftover(url: url, category: directory, isSystem: isSystem))
                }
            }
        }
        return found
    }
}

struct Matcher {
    /// Folders where apps commonly store data under their display name instead of their identifier.
    static let nameDirectories: Set<String> = [
        "Application Support", "Caches", "Logs", "Preferences", "Saved Application State",
    ]
    static let strippedExtensions: Set<String> = ["plist", "savedstate", "binarycookies"]
    /// Names too generic, or too likely to be a shared vendor or system folder, to match on.
    static let genericNames: Set<String> = [
        "adobe", "agent", "app", "apple", "application", "google", "helper", "installer", "launcher",
        "microsoft", "setup", "uninstaller", "update", "updater",
    ]

    let app: AppInfo
    let id: String?
    let prefix: String?
    let names: Set<String>

    init(app: AppInfo) {
        self.app = app
        let rawID = app.bundleID?.lowercased()
        id = rawID.flatMap { Self.isReverseDNS($0) ? $0 : nil }
        prefix = id.flatMap(Self.identifierPrefix)
        let candidates = [app.name, app.bundleName].compactMap { $0?.lowercased() }
        names = Set(candidates.filter { $0.count >= 3 && !Self.genericNames.contains($0) })
    }

    /// Two-segment identifiers such as com.acme are vendor namespaces, never prefixes.
    static func identifierPrefix(_ id: String) -> String? {
        id.split(separator: ".").count >= 3 ? id + "." : nil
    }

    func claims(_ original: String, in directory: String) -> Bool {
        let entry = original.lowercased()
        let stem = Self.stem(entry)
        guard !CullBuild.protectedNames.contains(stem) else { return false }
        if let id {
            if directory == "Group Containers" {
                return entry == "group.\(id)" || Self.isTeamPrefixed(original, id: id)
            }
            if entry == id || stem == id { return true }
            if let prefix, entry.hasPrefix(prefix) { return true }
        }
        return Self.nameDirectories.contains(directory) && (names.contains(entry) || names.contains(stem))
    }

    static func stem(_ entry: String) -> String {
        guard let dot = entry.lastIndex(of: "."),
              strippedExtensions.contains(String(entry[entry.index(after: dot)...]))
        else { return entry }
        return String(entry[..<dot])
    }

    /// `com.acme.app`: at least two non-empty segments of letters, digits, `-` and `_`.
    static func isReverseDNS(_ id: String) -> Bool {
        let segments = id.split(separator: ".", omittingEmptySubsequences: false)
        return segments.count >= 2 && segments.allSatisfy { segment in
            !segment.isEmpty && segment.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        }
    }

    /// `AB12CD34EF.com.acme.app`: a developer team ID (10 capitals and digits) in front of the identifier.
    static func isTeamPrefixed(_ entry: String, id: String) -> Bool {
        guard entry.lowercased().hasSuffix("." + id) else { return false }
        let team = entry.dropLast(id.count + 1)
        return team.count == 10 && team.allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber) }
    }
}
