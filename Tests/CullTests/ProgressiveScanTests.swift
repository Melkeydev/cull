import CullCore
import Foundation
import Testing
@testable import Cull

@MainActor @Suite struct ProgressiveScanTests {
    @Test func listAndReviewWorkBeforeAndAfterTheFirstMeasurement() async throws {
        let fixture = AppFixture()
        defer { fixture.cleanUp() }
        let app = try fixture.make("Old", id: "test.old").withSize(0, source: .pending)
        let expected = DiskSize.of(app.id)
        let model = fixture.model([])
        await model.scan { _ in ([app], .off) }
        #expect(model.visible == [app] && model.canInspect)
        #expect(model.heroFigure.value == "1" && model.heroFigure.unit == "app")
        #expect(model.note(for: app).contains("Measuring"))
        model.toggle(app)
        await model.review()
        await model.sizeTask?.value
        #expect(model.plan?.totalBytes == expected)
        #expect(model.selected.map(\.size) == [expected])
        #expect(model.visible.allSatisfy { $0.hasSize })
        model.plan = nil
        await model.scan { _ in ([app], .off) }
        #expect(model.sizeTask == nil)
        #expect(model.selected.first?.sizeState == .cached)
        #expect(model.selected.first?.size == expected)
        await model.review()
        #expect(model.plan?.entries.first?.app.sizeState == .known)
        #expect(model.plan?.totalBytes == expected)
    }

    @Test func replacingAListCancelsStaleResultsAndDoesNotUndoKeep() async throws {
        let fixture = AppFixture()
        defer { fixture.cleanUp() }
        let app = try fixture.make("Old", id: "test.old").withSize(0, source: .pending)
        let replacement = try fixture.make("New", id: "test.new")
        let model = fixture.model([])
        await model.scan { _ in ([app], .off) }
        let first = try #require(model.sizeTask)
        model.toggle(app)
        model.setKept(true, for: app)
        await model.scan { _ in ([app.withSize(91), replacement], .off) }
        await first.value
        #expect(first.isCancelled)
        #expect(model.sizeTask == nil && model.apps.count == 2)
        #expect(model.selection.isEmpty && model.visible == [replacement])
        #expect(model.kept == [app.withSize(91)])
    }

    @Test func securityPausesDiskWalksUntilTheUnusedListNeedsThem() async throws {
        let fixture = AppFixture()
        defer { fixture.cleanUp() }
        let app = try fixture.make("Old", id: "test.old").withSize(0, source: .pending)
        let measured = try fixture.make("New", id: "test.new")
        let model = fixture.model([])
        await model.scan { _ in ([app, measured], .off) }
        let first = try #require(model.sizeTask)
        model.toggle(app)
        model.mode = .security
        await first.value
        #expect(first.isCancelled && model.sizeTask == nil)
        #expect(model.apps == [app, measured])
        #expect(!model.note(for: app).contains("Measuring"))
        model.mode = .unused
        await model.sizeTask?.value
        #expect(model.selected.map(\.size) == [DiskSize.of(app.id)])
        #expect(model.apps.last == measured)
    }

    @Test func unknownSizesAreAlwaysLastAndNeverAddedAsZero() throws {
        let fixture = AppFixture()
        defer { fixture.cleanUp() }
        let a = try fixture.make("Old", id: "test.old").withSize(0, source: .pending)
        let b = try fixture.make("New", id: "test.new")
        let model = fixture.model([a, b])
        #expect(model.visible == [b, a])
        model.sort(by: .size)
        #expect(model.visible == [b, a])
        model.search = "new"
        #expect(model.heroFigure.unit != "apps")
        model.search = ""
        model.apps = [a.withSize(0, source: .unavailable), b]
        #expect(model.heroCaption.lead.contains("unavailable"))
        #expect(model.heroFigure.unit == "apps")
        #expect(model.visible.last?.sizeText == "Unknown")
    }
}
