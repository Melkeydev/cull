import Foundation
@testable import CullCore

/// A throwaway directory tree standing in for a Mac: app folders, a user Library, a system Library.
struct Sandbox {
    let root: URL
    var apps: URL { root.appending(path: "Applications") }
    var userLibrary: URL { root.appending(path: "Home/Library") }
    var systemLibrary: URL { root.appending(path: "Library") }

    init() throws {
        // Resolved so paths match what `standardizedFileURL` produces (/var → /private/var).
        root = FileManager.default.temporaryDirectory
            .appending(path: "cull-tests-\(UUID().uuidString)").resolvingSymlinksInPath()
        for directory in [apps, userLibrary, systemLibrary] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult
    func makeApp(_ relativePath: String, bundleID: String, isBackgroundOnly: Bool = false) throws -> URL {
        let url = apps.appending(path: relativePath)
        let contents = url.appending(path: "Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        var plist: [String: Any] = ["CFBundleIdentifier": bundleID, "CFBundleShortVersionString": "1.2"]
        if isBackgroundOnly { plist["LSBackgroundOnly"] = true }
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: contents.appending(path: "Info.plist"))
        return url
    }

    @discardableResult
    func touch(_ relativePath: String, in library: URL, modified: Date? = nil) throws -> URL {
        let url = library.appending(path: relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: url)
        if let modified {
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
        }
        return url
    }

    func app(_ name: String, id: String?, bundleName: String? = nil) -> AppInfo {
        AppInfo(url: apps.appending(path: "\(name).app"), name: name, bundleName: bundleName, bundleID: id)
    }

    var finder: LeftoverFinder { LeftoverFinder(userLibrary: userLibrary, systemLibrary: systemLibrary) }
    var policy: RemovalPolicy {
        RemovalPolicy(appRoots: [apps], userLibrary: userLibrary, systemLibrary: systemLibrary,
                      userTrash: root.appending(path: ".Trash"))
    }
}

/// Moves "trashed" items into a `.Trash` folder inside the sandbox; can be told to refuse some.
struct FakeTrasher: Trasher {
    let bin: URL
    var refuse: Set<URL> = []

    init(in box: Sandbox, refuse: Set<URL> = []) {
        bin = box.root.appending(path: ".Trash")
        self.refuse = refuse
    }

    func trash(_ urls: [URL]) async -> TrashOutcome {
        try? FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        var outcome = TrashOutcome()
        for url in urls {
            let destination = bin.appending(path: "\(UUID().uuidString)-\(url.lastPathComponent)")
            do {
                if refuse.contains(url) { throw CocoaError(.fileWriteNoPermission) }
                try FileManager.default.moveItem(at: url, to: destination)
                outcome.locations[url] = destination
            } catch {
                outcome.failed[url] = "refused"
            }
        }
        return outcome
    }

    func putBack(_ items: [Receipt.Item]) async -> [URL: String] {
        var failures: [URL: String] = [:]
        for item in items {
            do {
                try FileManager.default.moveItem(at: item.trashed, to: item.original)
            } catch {
                failures[item.original] = error.localizedDescription
            }
        }
        return failures
    }
}
