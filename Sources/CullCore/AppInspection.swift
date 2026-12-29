import CryptoKit
import Darwin
import Foundation

/// A Finder drop requests information about one copy. It never adds a path to the inventory.
public struct AppInspection: Identifiable, Sendable {
    public enum Problem: Error, Equatable, LocalizedError {
        case oneApp, invalidApp

        public var errorDescription: String? {
            switch self {
            case .oneApp: "Choose one Mac app at a time."
            case .invalidApp: "Choose an app on this Mac. Open a disk image first if your app is inside one."
            }
        }
    }

    public let app: AppInfo
    public let listed: Bool
    public var id: URL { app.url }

    public init(_ app: AppInfo, listed: Bool) {
        self.app = app
        self.listed = listed
    }

    public static func resolve(_ urls: [URL], in inventory: [AppInfo]) throws -> Self {
        guard urls.count == 1, let input = urls.first else { throw Problem.oneApp }
        guard let path = localPath(input), let info = bundleInfo(at: path) else { throw Problem.invalidApp }
        // A download with the same ID and an app replaced since the scan are both inspect-only.
        if let match = inventory.first(where: { localPath($0.url) == path }),
           match.bundleID == info["CFBundleIdentifier"] as? String,
           match.version == nil || match.version == info["CFBundleShortVersionString"] as? String {
            return Self(match, listed: true)
        }
        // Inspect downloaded copies without registering them, opening them or reading app data.
        let url = URL(filePath: input.path)
        let name = url.deletingPathExtension().lastPathComponent
        return Self(AppInfo(url: url, name: name, bundleID: nil), listed: false)
    }

    /// Bundle may cache an older Info.plist across an in-place update. Read this copy again.
    static func localMetadata(_ url: URL) -> [String: Any]? {
        localPath(url).flatMap(bundleInfo)
    }

    package static func metadataMatches(_ app: AppInfo) -> Bool {
        guard let info = localMetadata(app.url) else { return false }
        return app.bundleID == info["CFBundleIdentifier"] as? String
            && app.version == info["CFBundleShortVersionString"] as? String
    }

    /// Match a fresh scan to one exact copy without putting its path in a URL or accepting
    /// any filenames from the sender. A move, update or replacement invalidates the request.
    package static func reviewKey(for app: AppInfo, nonce: UUID) -> String? {
        struct Copy: Encodable {
            let nonce: UUID
            let path: String
            let file: FileIdentity
            let bundleID: String?
            let version: String?
        }
        guard let identity = FileIdentity(app.url) else { return nil }
        let copy = Copy(nonce: nonce, path: app.url.path, file: identity, bundleID: app.bundleID, version: app.version)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let encoded = try? encoder.encode(copy) else { return nil }
        return SHA256.hash(data: encoded).map { String(format: "%02x", $0) }.joined()
    }

    /// Check the original spelling before Foundation can collapse a link followed by "..".
    private static func localPath(_ url: URL) -> String? {
        guard url.isFileURL, ["", "localhost"].contains(url.host?.lowercased() ?? ""),
              url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil,
              url.pathExtension.lowercased() == "app", url.path.hasPrefix("/"),
              !url.path(percentEncoded: false).contains("\0"),
              !url.path(percentEncoded: true).lowercased().contains("%2f"),
              url.baseURL?.relativePath.split(separator: "/").contains("..") != true,
              !url.relativePath.split(separator: "/").contains("..") else { return nil }
        let parts = url.path.split(separator: "/").filter { $0 != "." }
        guard let root = parts.first, !parts.contains("..") else { return nil }
        let path = "/" + parts.joined(separator: "/")
        // Darwin exposes these directories through system links to /private.
        if ["tmp", "var", "etc"].contains(root),
           let target = try? FileManager.default.destinationOfSymbolicLink(atPath: "/\(root)"),
           target == "private/\(root)" || target == "/private/\(root)" {
            return "/private" + path
        }
        return path
    }

    private static func bundleInfo(at path: String) -> [String: Any]? {
        // Refuse links anywhere in the path, including Contents and the plist itself.
        let flags = O_RDONLY | O_CLOEXEC | O_NOFOLLOW_ANY | O_NONBLOCK
        let app = open(path, flags | O_DIRECTORY)
        guard app >= 0 else { return nil }
        defer { close(app) }
        var disk = statfs()
        guard fstatfs(app, &disk) == 0, disk.f_flags & UInt32(MNT_LOCAL) != 0 else { return nil }

        // Bound the read even for malformed downloads such as a pipe or a huge sparse file.
        let fd = openat(app, "Contents/Info.plist", flags)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var file = stat()
        guard fstat(fd, &file) == 0, file.st_mode & S_IFMT == S_IFREG,
              file.st_size > 0, file.st_size <= 16 * 1024 * 1024 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let data = try? handle.read(upToCount: Int(file.st_size) + 1), data.count == file.st_size,
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        // Older apps may have no bundle identifier.
        let keys = ["CFBundleIdentifier", "CFBundleExecutable", "CFBundleName", "CFBundleDisplayName"]
        guard info["CFBundlePackageType"] as? String == "APPL"
                || keys.contains(where: { (info[$0] as? String)?.isEmpty == false }) else { return nil }
        return info
    }

    public func canReview(in inventory: [AppInfo], policy: RemovalPolicy = RemovalPolicy()) -> Bool {
        guard listed, policy.permitsApp(id) else { return false }
        return inventory.contains { $0.id == id && $0.bundleID == app.bundleID && $0.usage != .running }
    }

    /// These are estimates based on the same matches as Review. Shared files are excluded.
    public func sizes(in inventory: [AppInfo], finder: LeftoverFinder = LeftoverFinder()) -> AppSizes {
        guard listed else { return AppSizes(bundle: DiskSize.of(id)) }
        let files = finder.find(for: [app], installed: inventory)[id] ?? []
        var caches: Int64 = 0, other: Int64 = 0
        for file in files {
            if Task.isCancelled { break }
            let bytes = DiskSize.of(file.url)
            if file.category == "Caches" && !file.isSystem { caches += bytes }
            else { other += bytes }
        }
        return AppSizes(bundle: app.measuringIfNeeded().size, caches: caches, other: other)
    }
}

public struct AppSizes: Equatable, Sendable {
    public let bundle: Int64
    public let caches: Int64
    public let other: Int64
    public var total: Int64 { bundle + caches + other }

    public init(bundle: Int64, caches: Int64 = 0, other: Int64 = 0) {
        self.bundle = bundle
        self.caches = caches
        self.other = other
    }
}
