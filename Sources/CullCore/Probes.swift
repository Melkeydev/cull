import CoreServices
import Darwin
import Foundation

/// What Spotlight already knows about a bundle. One in-process lookup, no `mdls` subprocess.
struct SpotlightFacts {
    var lastUsed: Date?
    var size: Int64?
    var dateAdded: Date?

    init(for url: URL) {
        let keys = ["kMDItemLastUsedDate", "kMDItemPhysicalSize", "kMDItemDateAdded"]
        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL),
              let attributes = MDItemCopyAttributes(item, keys as CFArray) as? [String: Any]
        else { return }
        size = (attributes[keys[1]] as? NSNumber)?.int64Value
        dateAdded = attributes[keys[2]] as? Date
        // For a bundle that is not in the index, Spotlight makes up a "last used" date from the
        // file's timestamps. Only an indexed bundle (one with a size or added date) has a real one.
        if size != nil || dateAdded != nil {
            lastUsed = attributes[keys[0]] as? Date
        }
    }
}

/// Newest write to the state an app keeps about itself. Spotlight has no open date for roughly
/// a quarter of apps; an app that saved preferences last week was used last week regardless.
enum Activity {
    static func newestWrite(bundleID: String?, name: String, library: URL) -> Date? {
        var paths = ["Application Support/\(name)"]
        if let bundleID {
            paths += [
                "Preferences/\(bundleID).plist",
                "Saved Application State/\(bundleID).savedState",
                "Caches/\(bundleID)",
                "HTTPStorages/\(bundleID)",
            ]
        }
        return paths.lazy.compactMap { newestWrite(at: library.appending(path: $0)) }.max()
    }

    /// A directory's own mtime only moves when entries are added or removed, so look one level in.
    private static func newestWrite(at url: URL) -> Date? {
        guard let own = modified(url) else { return nil }
        let children = (try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return children.lazy.compactMap(modified).max().map { max($0, own) } ?? own
    }

    private static func modified(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }
}

public enum RunningProcesses {
    /// Paths of the outermost `.app` bundles that any process, GUI or background, is executing from.
    public static func bundlePaths() -> Set<String> {
        let capacity = Int(proc_listallpids(nil, 0)) + 128
        var pids = [pid_t](repeating: 0, count: capacity)
        let count = Int(proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.stride)))
        var buffer = [CChar](repeating: 0, count: 4096)
        var bundles: Set<String> = []
        for pid in pids.prefix(max(count, 0)) where pid > 0 {
            guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { continue }
            let path = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            if let end = path.range(of: ".app/") {
                bundles.insert(String(path[..<end.lowerBound]) + ".app")
            }
        }
        return bundles
    }
}

public enum DiskSize {
    /// Allocated bytes of a file or of everything under a directory. Walks with `fts`, which
    /// reads sizes straight from the file system without building a URL for every file.
    public static func of(_ url: URL) -> Int64 {
        walk(url, cancellable: false) ?? 0
    }

    /// Background measurements can be superseded by a fresh scan. Never cache partial walks.
    static func walk(_ url: URL, cancellable: Bool, stopAtFirstFile: Bool = false) -> Int64? {
        if cancellable && Task.isCancelled { return nil }
        let path = strdup(url.path)
        defer { free(path) }
        var roots = [path, nil]
        guard let tree = fts_open(&roots, FTS_PHYSICAL | FTS_NOCHDIR, nil) else { return nil }
        defer { fts_close(tree) }
        var total: Int64 = 0
        var visited = 0
        var complete = true
        while let entry = fts_read(tree) {
            if cancellable {
                visited &+= 1
                if visited & 255 == 0 && Task.isCancelled { return nil }
            }
            switch Int32(entry.pointee.fts_info) {
            case FTS_F:
                if let status = entry.pointee.fts_statp { total += Int64(status.pointee.st_blocks) * 512 }
                if stopAtFirstFile && total > 0 { return total }
            case FTS_DNR, FTS_ERR, FTS_NS:
                complete = false
            default: break
            }
        }
        if cancellable && (!complete || errno != 0 || Task.isCancelled) { return nil }
        return total
    }

    /// The size of each item, worked out side by side.
    public static func of(_ urls: [URL]) -> [Int64] {
        urls.concurrentMap { of($0) }
    }
}

extension Array where Element: Sendable {
    /// `map` spread across the processor's cores. The order is kept.
    func concurrentMap<T: Sendable>(_ transform: @Sendable (Element) -> T) -> [T] {
        guard count > 1 else { return map(transform) }
        return [T](unsafeUninitializedCapacity: count) { buffer, initialized in
            nonisolated(unsafe) let slots = buffer.baseAddress!
            DispatchQueue.concurrentPerform(iterations: count) { index in
                (slots + index).initialize(to: transform(self[index]))
            }
            initialized = count
        }
    }
}
