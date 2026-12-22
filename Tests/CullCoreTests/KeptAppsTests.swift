import Foundation
import Testing
@testable import CullCore

@Suite struct KeptAppsTests {
    @Test func protectsAllCopiesAcrossUpdatesAndMoves() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let original = box.app("Studio", id: "com.example.studio")
        let copy = box.app("Older/Studio", id: "com.example.Studio")
        let update = box.app("New Studio", id: "com.example.STUDIO")
        let sameName = box.app("Studio", id: "com.other.studio")

        var kept = KeptApps()
        kept.set(true, for: original)
        kept.set(true, for: copy)
        #expect(kept.storedKeys == ["id:com.example.studio"])
        #expect(kept.contains(update))
        #expect(!kept.contains(sameName))
        #expect(!kept.contains(box.app("Studio", id: "com.example.studio.helper")))

        let inventory = AppInventory([original, copy])
        let group = try #require(inventory.apps.first)
        #expect(kept.contains(group))
        #expect(inventory.copies[group.id]?.allSatisfy(kept.contains) == true)
        kept.set(false, for: update)
        #expect(!kept.contains(original))
        #expect(!kept.contains(copy))
    }

    @Test func appsWithoutAnIdentifierUseOnlyTheirOwnStandardizedPath() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = box.app("Editor", id: nil)
        var kept = KeptApps()
        kept.set(true, for: app)
        #expect(kept.contains(box.app("Subfolder/../Editor", id: "")))
        #expect(!kept.contains(box.app("Other/Editor", id: nil)))
        #expect(!kept.contains(box.app("Different", id: app.url.path)))
        kept.set(false, for: box.app("Editor", id: ""))
        #expect(kept.storedKeys.isEmpty)
    }

    @Test func keysSurviveAPreferenceRoundTripWithoutWritingToUserDefaults() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let a = box.app("Local", id: nil)
        let b = box.app("Remote", id: "org.example.remote")
        var kept = KeptApps()
        kept.set(true, for: a)
        kept.set(true, for: b)
        let data = try PropertyListEncoder().encode(kept.storedKeys)
        var restored = KeptApps(try PropertyListDecoder().decode([String].self, from: data))
        #expect(restored == kept)
        restored.set(false, for: a)
        #expect(!restored.contains(a))
        #expect(restored.contains(b))
    }

    @Test func reminderExcludesKeptCopiesFromCountsAndBytes() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let original = AppInfo(url: box.apps.appending(path: "Design.app"), name: "Design",
                               bundleID: "org.example.design", size: 2_000_000_000, installed: .distantPast)
        let copy = AppInfo(url: box.apps.appending(path: "Old Design.app"), name: "Old Design",
                           bundleID: "org.example.design", size: 1_000_000_000, installed: .distantPast)
        let other = AppInfo(url: box.apps.appending(path: "Player.app"), name: "Player",
                            bundleID: nil, size: 5_000_000_000, installed: .distantPast)
        var kept = KeptApps()
        kept.set(true, for: copy)
        let grouped = AppInventory([original, copy, other]).apps
        let message = NudgeAgent.message(for: grouped, idleDays: 180, idleLabel: "6 months", excluding: kept)
        #expect(message?.title == "1 app unused for 6 months or more")
        #expect(message?.body.contains(other.size.formatted(.byteCount(style: .file))) == true)
        kept.set(true, for: other)
        #expect(NudgeAgent.message(for: grouped, idleDays: 180, idleLabel: "6 months", excluding: kept) == nil)
    }

    @Test func protectingOneAppPreservesItsFilesDuringOtherRemovals() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = box.app("Editor", id: "org.example.editor")
        let helper = box.app("Preview", id: "org.example.editor.preview")
        let installed = [app, helper]
        var kept = KeptApps()
        kept.set(true, for: helper)
        let previewFile = try box.touch("Caches/org.example.editor.preview", in: box.userLibrary)
        let targets = installed.filter { !kept.contains($0) }
        let matches = box.finder.find(for: targets, installed: installed)
        #expect(!matches.values.flatMap { $0 }.contains(where: { $0.url == previewFile }))
    }
}
