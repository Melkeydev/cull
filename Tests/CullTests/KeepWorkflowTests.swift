import CullCore
import Foundation
import Testing
@testable import Cull

@MainActor @Suite struct KeepWorkflowTests {
    private func app(_ name: String, id: String) -> AppInfo {
        AppInfo(url: URL(filePath: "/Fixtures/\(name).app", directoryHint: .isDirectory),
                name: name, bundleID: id, installed: .distantPast)
    }

    /// Stage before any interaction so Keep only changes this model. Never scan or move files.
    private func staged(_ apps: [AppInfo]) -> AppModel {
        let policy = RemovalPolicy(appRoots: [URL(filePath: "/Fixtures")])
        let model = AppModel(receiptStore: nil, preferences: nil, policy: policy)
        model.stage(apps)
        model.filter = .halfYear
        return model
    }

    @Test func keptAppsStayInSecurityAndCanBeUnkeptFromAllApps() {
        let editor = app("Editor", id: "org.example.editor")
        let model = staged([editor])
        #expect(model.visible == [editor])
        model.setKept(true, for: editor)
        #expect(model.visible.isEmpty)
        #expect(model.timelineApps.isEmpty)
        #expect(model.kept == [editor])

        model.mode = .security
        #expect(model.timelineApps == [editor])
        model.mode = .unused
        model.filter = .all
        #expect(model.visible == [editor])
        #expect(model.idle.isEmpty)
        model.toggle(editor)
        #expect(model.selection.isEmpty)
        model.toggleAll()
        #expect(model.selection.isEmpty)
        #expect(!model.allSelected)

        model.setKept(false, for: editor)
        model.filter = .halfYear
        #expect(model.visible == [editor])
        #expect(model.timelineApps == [editor])
        #expect(model.selection.isEmpty)
        model.toggle(editor)
        #expect(model.selected == [editor])
    }

    @Test func keepProtectsEveryCopyEvenWhenSearchHidesTheGroup() throws {
        let editor = app("Editor", id: "org.example.editor")
        let copy = app("Old Editor", id: "org.example.Editor")
        let player = app("Player", id: "org.example.player")
        let model = staged([editor, copy, player])
        let group = try #require(model.visible.first { model.inventory.copies[$0.id] != nil })
        model.toggleAll()
        #expect(model.selected == [player])
        model.toggle(group)
        #expect(model.inspectingCopies == group)
        #expect(!model.isSelected(group))
        model.toggleCopy(editor)
        model.toggleCopy(copy)
        #expect(model.selection == [editor.id, copy.id, player.id])
        #expect(model.isSelected(group))

        model.search = player.name
        model.setKept(true, for: copy)
        #expect(model.selection == [player.id])
        #expect(!model.isSelected(group))
        #expect(model.isKept(editor))
        #expect(model.isKept(copy))
        model.toggleCopy(editor)
        #expect(model.selected == [player])

        model.search = ""
        #expect(model.visible == [player])
        model.setKept(false, for: group)
        #expect(!model.isKept(editor))
        #expect(!model.isKept(copy))
        #expect(model.selected == [player])
    }

    @Test func keepingASelectedAppInvalidatesTheReviewAndRejectsStaleSelections() {
        let editor = app("Editor", id: "org.example.editor")
        let player = app("Player", id: "org.example.player")
        let model = staged([editor, player])
        model.toggleAll()
        model.plan = RemovalPlan(entries: model.selected.map { .init(app: $0, items: []) })
        #expect(model.plan?.entries.count == 2)

        model.setKept(true, for: editor)
        #expect(model.plan == nil)
        #expect(model.selection == [player.id])
        model.selection.insert(editor.id)
        #expect(!model.isSelected(editor))
        #expect(model.selected == [player])
    }
}
