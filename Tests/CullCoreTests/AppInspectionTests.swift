import Foundation
import Testing
@testable import CullCore

@Suite struct AppInspectionTests {
    @Test func aDropChoosesOnlyTheExactCopy() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let a = try box.makeApp("Main.app", bundleID: "test.example.main")
        let b = try box.makeApp("Other/Main.app", bundleID: "test.example.main")
        let installed = [AppInfo(url: a, name: "Main", bundleID: "test.example.main")]
        let known = try AppInspection.resolve([URL(filePath: a.path, directoryHint: .notDirectory)], in: installed)
        #expect(known.id == a)
        #expect(known.canReview(in: installed, policy: box.policy))
        #expect(!known.canReview(in: [], policy: box.policy))
        let running = AppInfo(url: a, name: "Main", bundleID: "test.example.main", usage: .running)
        #expect(!known.canReview(in: [running], policy: box.policy))
        let replaced = AppInfo(url: a, name: "Main", bundleID: "test.example.other")
        #expect(!known.canReview(in: [replaced], policy: box.policy))
        let unlisted = try AppInspection.resolve([b], in: installed)
        #expect(!unlisted.listed)
        #expect(unlisted.id.path == b.path)
        #expect(!unlisted.canReview(in: installed, policy: box.policy))
        #expect(unlisted.sizes(in: installed, finder: box.finder) == AppSizes(bundle: DiskSize.of(b)))
    }

    @Test func rejectsNonAppsLinksMultipleFilesAndRemoteURLs() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let real = try box.makeApp("Test.app", bundleID: "com.example.test")
        let alias = box.apps.appending(path: "Alias.app")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: real)
        let file = try box.touch("File.app", in: box.apps)
        let invalid = [file, alias, box.apps, box.apps.appending(path: "Missing.app"),
                       URL(string: "https://example.com/Test.app")!, URL(string: "file://example.com/Test.app")!]
        for url in invalid {
            #expect(throws: AppInspection.Problem.invalidApp) { try AppInspection.resolve([url], in: []) }
        }
        #expect(throws: AppInspection.Problem.oneApp) { try AppInspection.resolve([real, real], in: []) }
        #expect(throws: AppInspection.Problem.oneApp) { try AppInspection.resolve([], in: []) }
    }

    @Test func linksInTheParentContentsOrPlistCannotBorrowAnotherApp() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let manager = FileManager.default
        let real = try box.makeApp("Real.app", bundleID: "org.example.real")
        let contents = real.appending(path: "Contents")
        let info = contents.appending(path: "Info.plist")
        let data = try Data(contentsOf: info)
        let linkedParent = box.root.appending(path: "Shortcut")
        try manager.createSymbolicLink(at: linkedParent, withDestinationURL: box.apps)
        let linkedContents = box.apps.appending(path: "Contents Link.app")
        try manager.createDirectory(at: linkedContents, withIntermediateDirectories: true)
        try manager.createSymbolicLink(at: linkedContents.appending(path: "Contents"), withDestinationURL: contents)
        let linkedPlist = box.apps.appending(path: "Plist Link.app")
        try manager.createDirectory(at: linkedPlist.appending(path: "Contents"), withIntermediateDirectories: true)
        try manager.createSymbolicLink(at: linkedPlist.appending(path: "Contents/Info.plist"), withDestinationURL: info)
        for url in [linkedParent.appending(path: "Real.app"), linkedContents, linkedPlist] {
            #expect(throws: AppInspection.Problem.invalidApp) { try AppInspection.resolve([url], in: []) }
        }
        #expect(try Data(contentsOf: info) == data)
    }

    @Test func rejectsTraversalBeforeResolvingAnInventoryPath() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let real = try box.makeApp("Sample.app", bundleID: "org.example.sample")
        try box.makeApp("Elsewhere/Sample.app", bundleID: "org.example.sample")
        let nested = box.apps.appending(path: "Elsewhere/Folder", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        let link = box.apps.appending(path: "Shortcut", directoryHint: .isDirectory)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: nested)
        let ambiguous = link.appending(path: "../Sample.app")
        let encoded = try #require(URL(string: link.absoluteString + "%2E%2E/Sample.app"))
        let relative = URL(filePath: "../Sample.app", relativeTo: link)
        let base = link.appending(path: "..", directoryHint: .isDirectory)
        let relativeToParent = URL(filePath: "Sample.app", relativeTo: base)
        let installed = [box.app("Sample", id: "org.example.sample")]
        for url in [ambiguous, encoded, relative, relativeToParent, box.apps.appending(path: "Elsewhere/../Sample.app")] {
            #expect(throws: AppInspection.Problem.invalidApp) { try AppInspection.resolve([url], in: installed) }
        }
        let stale = AppInfo(url: ambiguous, name: "Sample", bundleID: "org.example.sample")
        #expect(try !AppInspection.resolve([real], in: [stale]).listed)
    }

    @Test func escapedSlashesAndNullBytesCannotStandInForLiteralFileNames() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        for code in ["2F", "00"] {
            let app = try box.makeApp("Tool%\(code)Name.app", bundleID: "org.example.tool")
            #expect(try AppInspection.resolve([app], in: []).id.path == app.path)
            let ambiguous = app.absoluteString.replacingOccurrences(of: "%25" + code, with: "%" + code)
            let url = try #require(URL(string: ambiguous))
            #expect(throws: AppInspection.Problem.invalidApp) { try AppInspection.resolve([url], in: []) }
        }
    }

    @Test func requiresAnActualPropertyListWithBundleMetadata() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = box.apps.appending(path: "Broken.app")
        let file = app.appending(path: "Contents/Info.plist")
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        #expect(throws: AppInspection.Problem.invalidApp) { try AppInspection.resolve([app], in: []) }
        try FileManager.default.removeItem(at: file)
        for bytes in [Data(), Data("broken".utf8), try PropertyListEncoder().encode(["A", "B"]),
                      try PropertyListEncoder().encode(["unrelated": "data"]),
                      try PropertyListEncoder().encode(["CFBundleIdentifier": 123])] {
            try bytes.write(to: file)
            #expect(throws: AppInspection.Problem.invalidApp) { try AppInspection.resolve([app], in: []) }
        }
    }

    @Test func legacyBundlesWorkThroughTheMacOSTemporaryDirectoryAlias() throws {
        let manager = FileManager.default
        let root = URL(filePath: "/tmp/cull-inspect-\(UUID().uuidString)")
        try manager.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: root) }
        let app = root.appending(path: "Old #1.app")
        let contents = app.appending(path: "Contents")
        try manager.createDirectory(at: contents, withIntermediateDirectories: true)
        let file = contents.appending(path: "Info.plist")
        try PropertyListEncoder().encode(["CFBundleExecutable": "Old"]).write(to: file)
        let installed = AppInfo(url: app, name: "Old #1", bundleID: nil)
        let physical = URL(filePath: "/private" + app.path)
        for url in [app, physical] {
            let target = try AppInspection.resolve([url], in: [installed])
            #expect(target.listed)
            #expect(target.id == app)
        }
    }

    @Test func anAppReplacedSinceTheScanIsInspectOnly() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let old = box.app("Studio", id: "org.example.old")
        let new = try box.makeApp("Studio.app", bundleID: "org.example.new")
        let target = try AppInspection.resolve([new], in: [old])
        #expect(!target.listed)
        #expect(!target.canReview(in: [old], policy: box.policy))
    }

    @Test func measuresFilesSeparatelyAndOmitsSharedData() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = box.app("Main", id: "org.example.main")
        let other = box.app("Other", id: "org.example.main")
        let caches = try box.touch("Caches/org.example.main/Cache", in: box.userLibrary)
        let data = try box.touch("Application Support/org.example.main/Library", in: box.userLibrary)
        let system = try box.touch("Caches/org.example.main/Settings", in: box.systemLibrary)
        let ignored = try box.touch("Caches/org.example.maintain/NotMine", in: box.userLibrary)
        for file in [caches, data, system, ignored] { try Data(repeating: 7, count: 32768).write(to: file) }
        let inspection = AppInspection(app, listed: true)
        let sizes = inspection.sizes(in: [app], finder: box.finder)
        #expect(sizes.caches == DiskSize.of(caches))
        #expect(sizes.other == DiskSize.of(data) + DiskSize.of(system))
        #expect(sizes.total == sizes.bundle + sizes.caches + sizes.other)
        #expect(inspection.sizes(in: [app, other], finder: box.finder) == AppSizes(bundle: app.size))
        #expect(FileManager.default.fileExists(atPath: data.path))
    }
}
