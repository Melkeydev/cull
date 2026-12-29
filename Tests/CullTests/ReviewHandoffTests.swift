import CullCore
import Foundation
import Testing
@testable import Cull

@MainActor @Suite struct ReviewHandoffTests {
    private func inventory(_ apps: [AppInfo], fixture: AppFixture, kept: KeptApps = KeptApps()) -> CLIInventory {
        CLIInventory(apps: apps, kept: kept, policy: fixture.policy, screenTime: .off, history: nil)
    }

    @Test func onlyOneCurrentInstalledCopyCanBeRequested() throws {
        let fixture = AppFixture()
        defer { fixture.cleanUp() }
        let app = try fixture.make("One", id: "test.example.one")
        let active = try fixture.make("Active", id: "test.example.active", usage: .running)
        let outside = try fixture.make("Download", id: "test.example.one", folder: fixture.root)
        var kept = KeptApps()
        kept.set(true, for: app)
        let input = inventory([app, active, outside], fixture: fixture, kept: kept)
        for copy in [app, active, outside] {
            #expect(throws: CLIProblem.blocked) { try ReviewRequest(AppInspection(copy, listed: true), in: input) }
        }
        #expect(throws: CLIProblem.notListed) { try ReviewRequest(AppInspection(app, listed: false), in: input) }
        let demo = CLISample.inventory()
        let sample = try demo.resolve("/Applications/Studio Reel.app")
        #expect(throws: CLIProblem.blocked) { try ReviewRequest(sample, in: demo) }
    }

    @Test func aRequestCannotSupplyFilesOrPickAnotherCopy() throws {
        let fixture = AppFixture()
        defer { fixture.cleanUp() }
        let app = try fixture.make("Example Tool", id: "test.example.tool")
        let second = try fixture.make("Example Copy", id: "test.example.tool")
        let input = inventory([app, second], fixture: fixture)
        let target = try input.resolve(second.url.path)
        let request = try ReviewRequest(target, in: input)
        let url = request.url
        #expect(ReviewRequest(url: url) == request)
        #expect(!url.absoluteString.contains("Example"))
        #expect(try ReviewRequest(target, in: input).url != url)
        #expect(ReviewRequest(url: app.url) == nil)
        #expect(ReviewRequest(url: url.appending(path: "other.app")) == nil)
        #expect(ReviewRequest(url: URL(string: url.absoluteString + "?plan=all")!) == nil)
        #expect(ReviewRequest(url: URL(string: url.absoluteString + "#extra")!) == nil)
        #expect(request.resolve(in: [app], policy: fixture.policy, kept: KeptApps()) == nil)
        #expect(request.resolve(in: [app, second], policy: fixture.policy, kept: KeptApps())?.id == second.id)
        var kept = KeptApps()
        kept.set(true, for: app)
        #expect(request.resolve(in: [second], policy: fixture.policy, kept: kept) == nil)
        let active = AppInfo(url: second.id, name: second.name, bundleID: second.bundleID, usage: .running)
        #expect(request.resolve(in: [active], policy: fixture.policy, kept: KeptApps()) == nil)
        let newer = AppInfo(url: second.id, name: second.name, bundleID: second.bundleID, version: "2.0")
        #expect(request.resolve(in: [newer], policy: fixture.policy, kept: KeptApps()) == nil)
        let info = second.url.appending(path: "Contents/Info.plist")
        let original = try Data(contentsOf: info)
        try PropertyListEncoder().encode(["CFBundleIdentifier": "test.example.tool", "CFBundleShortVersionString": "2.0"])
            .write(to: info)
        #expect(!request.matches(second))
        try original.write(to: info)
        #expect(request.matches(second))
        try FileManager.default.moveItem(at: second.url, to: fixture.root.appending(path: "Previous.app"))
        let replacement = try fixture.make("Example Copy", id: "test.example.tool")
        #expect(!request.matches(replacement))
        #expect(request.resolve(in: [replacement], policy: fixture.policy, kept: KeptApps()) == nil)
    }

    @Test func onlyAnOutstandingRequestCanOpenReviewAndItNeverMovesAnything() async throws {
        let fixture = AppFixture()
        defer { fixture.cleanUp() }
        let app = try fixture.make("One", id: "test.example.one")
        let other = try fixture.make("Other", id: "test.example.other")
        let input = inventory([app, other], fixture: fixture)
        let request = try ReviewRequest(input.resolve(app.url.path), in: input)
        // Darwin's self.* notifications stay in this test process.
        let namespace = "self.cull.tests"
        #expect(ReviewHandoff.receive(request.url, namespace: namespace) == nil)
        let sender = try #require(ReviewHandoff.sending(request, namespace: namespace))
        let receiver = try #require(ReviewHandoff.receive(request.url, namespace: namespace))
        #expect(ReviewHandoff.receive(request.url, namespace: namespace) == nil)
        let model = fixture.model([app, other])
        model.toggleCopy(other)
        let target = try #require(receiver.request.resolve(in: model.apps, policy: model.policy, kept: model.keptApps))
        // The cache only appeared after the CLI's scan. Review must rebuild its own file list.
        let cache = fixture.library.appending(path: "Caches/test.example.one")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        await model.review(only: target, handoff: receiver)
        let plan = try #require(model.plan)
        #expect(plan.requests.map(\.app) == [app.id])
        #expect(plan.requests.flatMap(\.leftovers).map(\.path) == [cache.path])
        #expect(model.selection == [other.id])
        #expect(!sender.isShown)
        receiver.finish(shown: true)
        #expect(sender.isShown)
        #expect(ReviewHandoff.receive(request.url, namespace: namespace) == nil)
        await model.review(only: AppInspection(other, listed: true))
        #expect(model.plan?.id == plan.id)
        model.plan = nil
        await model.review(only: target, handoff: receiver)
        #expect(model.plan == nil && model.receipts.isEmpty)
        #expect(FileManager.default.fileExists(atPath: app.url.path))
        #expect(FileManager.default.fileExists(atPath: cache.path))
    }
}
