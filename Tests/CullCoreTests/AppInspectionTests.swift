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
