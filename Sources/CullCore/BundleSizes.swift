import Darwin
import Foundation

/// A window's short-lived fallback measurements. Spotlight always takes precedence.
/// Review and inspection measure these bundles again because an edit deep in the tree
/// need not update the enclosing directory's timestamps.
package struct BundleSizes: Sendable {
    private struct Stamp: Equatable, Sendable {
        let device: dev_t
        let inode: ino_t
        let changed: time_t
        let nanos: Int

        init?(_ url: URL) {
            var info = stat()
            guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT != S_IFLNK else { return nil }
            device = info.st_dev
            inode = info.st_ino
            changed = info.st_ctimespec.tv_sec
            nanos = info.st_ctimespec.tv_nsec
        }
    }

    private struct Key: Equatable, Sendable {
        let bundle: Stamp
        let contents: Stamp
        let info: Stamp
        let executableFolder: Stamp?
        let resources: Stamp?
        let version: String?
        let id: String?

        init?(_ app: AppInfo) {
            let root = app.url.appending(path: "Contents")
            guard let bundle = Stamp(app.url), let contents = Stamp(root),
                  let info = Stamp(root.appending(path: "Info.plist")) else { return nil }
            self.bundle = bundle
            self.contents = contents
            self.info = info
            executableFolder = Stamp(root.appending(path: "MacOS"))
            resources = Stamp(root.appending(path: "Resources"))
            version = app.version
            id = app.bundleID
        }
    }

    private struct Sample: Sendable {
        let key: Key
        let bytes: Int64
        let expires: ContinuousClock.Instant
    }

    private var samples: [URL: Sample] = [:]

    package init() {}

    /// Drop removed, replaced or expired copies. A hit never extends its own lifetime.
    package mutating func reuse(in apps: [AppInfo], now: ContinuousClock.Instant = .now) -> [AppInfo] {
        var retained: [URL: Sample] = [:]
        let result = apps.map { app in
            guard app.isSizePending, let sample = samples[app.id], sample.expires > now,
                  Key(app) == sample.key else { return app }
            retained[app.id] = sample
            return app.withSize(sample.bytes, source: .cached)
        }
        samples = retained
        return result
    }

    /// Coalesce updates. A large bundle can take seconds while the rest are already usable.
    package mutating func finish(
        _ apps: [AppInfo],
        progress: @Sendable ([AppInfo], BundleSizes) async -> Void = { _, _ in },
        measure: @escaping @Sendable (URL) -> Int64? = { DiskSize.walk($0, cancellable: true) }
    ) async -> [AppInfo]? {
        var result = apps
        let indices = apps.indices.filter { apps[$0].isSizePending }
        var pending = indices.makeIterator()
        var remaining = indices.count
        var nextUpdate = ContinuousClock.now + .milliseconds(350)
        await withTaskGroup(of: (Int, Int64?, Key?).self) { group in
            func enqueue() {
                guard !Task.isCancelled, let index = pending.next() else { return }
                let app = apps[index]
                group.addTask(priority: .utility) {
                    let before = Key(app)
                    guard !Task.isCancelled, let bytes = measure(app.url) else { return (index, nil, nil) }
                    return (index, bytes, bytes > 0 && before == Key(app) ? before : nil)
                }
            }
            for _ in 0..<4 { enqueue() }
            for await (index, bytes, key) in group {
                if Task.isCancelled { group.cancelAll(); break }
                let app = apps[index]
                result[index] = app.withSize(bytes ?? 0, source: bytes == nil ? .unavailable : .known)
                if let key, let bytes {
                    samples[app.id] = Sample(key: key, bytes: bytes, expires: .now + .seconds(120))
                }
                enqueue()
                remaining -= 1
                if remaining > 0 && (remaining == 1 || .now >= nextUpdate) {
                    await progress(result, self)
                    nextUpdate = .now + .milliseconds(350)
                }
            }
        }
        return Task.isCancelled ? nil : result
    }
}
