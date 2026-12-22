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
        guard input.isFileURL, input.host == nil || input.host == "" || input.host == "localhost",
              input.pathExtension.lowercased() == "app" else { throw Problem.invalidApp }
        let url = input.standardizedFileURL
        let properties = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .volumeIsLocalKey])
        guard properties?.isDirectory == true, properties?.isSymbolicLink == false, properties?.volumeIsLocal == true,
              FileManager.default.isReadableFile(atPath: url.appending(path: "Contents/Info.plist").path)
        else { throw Problem.invalidApp }
        // Compare paths, never bundle IDs or display names. The same app might be in Downloads.
        if let match = inventory.first(where: { $0.url.standardizedFileURL.path == url.path }) {
            return Self(match, listed: true)
        }
        // Inspect downloaded copies without registering them, opening them or reading app data.
        let name = url.deletingPathExtension().lastPathComponent
        return Self(AppInfo(url: url, name: name, bundleID: nil), listed: false)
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
        return AppSizes(bundle: app.size, caches: caches, other: other)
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
