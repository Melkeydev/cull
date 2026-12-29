import Foundation
import Testing
@testable import Cull

@Suite struct AgentSkillTests {
    private struct Fixture {
        let root = FileManager.default.temporaryDirectory.appending(path: "skill-\(UUID().uuidString)")
        var home: URL { root.appending(path: "Sample User") }
        var source: URL { root.appending(path: "Apps/Cull Preview.app/Contents/Resources/cull") }
        var skills: AgentSkills { AgentSkills(home: home, source: source) }

        init() throws {
            let manager = FileManager.default
            try manager.createDirectory(at: home, withIntermediateDirectories: true)
            try manager.createDirectory(at: source.appending(path: "scripts"), withIntermediateDirectories: true)
            try Data("Sample skill".utf8).write(to: source.appending(path: "SKILL.md"))
            let runner = source.appending(path: "scripts/cull")
            try Data("#!/bin/bash\nexit 0\n".utf8).write(to: runner)
            try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: runner.path)
        }

        func cleanUp() { try? FileManager.default.removeItem(at: root) }
    }

    @Test func openingAndClosingTheSheetNeedsNoSetup() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        for client in AgentSkills.Client.allCases {
            #expect(fixture.skills.status(for: client) == .available)
            #expect(fixture.skills.remove(for: client) == .available)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.home.path).isEmpty)
    }

    @Test func theCopiedQuestionInvokesTheChosenSkillInOneChatMessage() {
        for (client, shortcut) in [(AgentSkills.Client.codex, "$cull"), (.claude, "/cull")] {
            #expect(client.prompt == shortcut + " " + AgentSkills.question)
            #expect(client.prompt.rangeOfCharacter(from: .newlines) == nil)
            #expect(!client.prompt.contains(client.location))
        }
    }

    @Test func theTwoClientsAreIndependentAndPointToTheBundledHelper() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let manager = FileManager.default
        let codex = fixture.home.appending(path: ".agents/skills/cull")
        let claude = fixture.home.appending(path: ".claude/skills/cull")
        #expect(fixture.skills.install(for: .codex) == .installed)
        #expect(fixture.skills.install(for: .codex) == .installed)
        #expect(try manager.destinationOfSymbolicLink(atPath: codex.path) == fixture.source.path)
        #expect(!manager.fileExists(atPath: fixture.home.appending(path: ".claude").path))
        #expect(fixture.skills.install(for: .claude) == .installed)
        #expect(try manager.destinationOfSymbolicLink(atPath: claude.path) == fixture.source.path)
        for link in [codex, claude] {
            #expect(manager.isExecutableFile(atPath: link.appending(path: "scripts/cull").path))
            #expect(try String(contentsOf: link.appending(path: "SKILL.md"), encoding: .utf8) == "Sample skill")
        }
        let unrelated = codex.deletingLastPathComponent().appending(path: "other-skill")
        try Data("unrelated".utf8).write(to: unrelated)
        #expect(fixture.skills.remove(for: .codex) == .available)
        #expect(fixture.skills.remove(for: .codex) == .available)
        #expect(try manager.contentsOfDirectory(atPath: codex.deletingLastPathComponent().path) == ["other-skill"])
        #expect(fixture.skills.status(for: .claude) == .installed)
        #expect(fixture.skills.remove(for: .claude) == .available)
        #expect(try String(contentsOf: unrelated, encoding: .utf8) == "unrelated")
        #expect(try String(contentsOf: fixture.source.appending(path: "SKILL.md"), encoding: .utf8) == "Sample skill")
    }

    @Test func neverTakesOverAnExistingFileFolderOrBrokenLink() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let manager = FileManager.default
        let codex = fixture.home.appending(path: ".agents/skills/cull")
        let claude = fixture.home.appending(path: ".claude/skills/cull")
        try manager.createDirectory(at: codex, withIntermediateDirectories: true)
        let old = codex.appending(path: "SKILL.md")
        try Data("personal".utf8).write(to: old)
        try manager.createDirectory(at: claude.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("another file".utf8).write(to: claude)
        for client in AgentSkills.Client.allCases {
            #expect(fixture.skills.status(for: client) == .occupied)
            #expect(fixture.skills.install(for: client) == .occupied)
            #expect(fixture.skills.remove(for: client) == .occupied)
        }
        #expect(try String(contentsOf: old, encoding: .utf8) == "personal")
        #expect(try String(contentsOf: claude, encoding: .utf8) == "another file")
        try manager.removeItem(at: claude)
        let elsewhere = fixture.source.path + "-other"
        try manager.createSymbolicLink(atPath: claude.path, withDestinationPath: elsewhere)
        #expect(fixture.skills.install(for: .claude) == .occupied)
        #expect(fixture.skills.remove(for: .claude) == .occupied)
        #expect(try manager.destinationOfSymbolicLink(atPath: claude.path) == elsewhere)
    }

    @Test func aChangedLinkIsCheckedAgainBeforeRemoval() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let manager = FileManager.default
        let link = fixture.home.appending(path: ".agents/skills/cull")
        #expect(fixture.skills.install(for: .codex) == .installed)
        try manager.removeItem(at: link)
        try manager.createSymbolicLink(at: link, withDestinationURL: fixture.root)
        #expect(fixture.skills.remove(for: .codex) == .occupied)
        #expect(try manager.destinationOfSymbolicLink(atPath: link.path) == fixture.root.path)
    }

    @Test func cannotWriteThroughAnAgentFolderOrSkillsFolderLink() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let manager = FileManager.default
        let redirected = fixture.root.appending(path: "Redirected")
        try manager.createDirectory(at: redirected, withIntermediateDirectories: true)
        try manager.createSymbolicLink(at: fixture.home.appending(path: ".agents"), withDestinationURL: redirected)
        try manager.createDirectory(at: fixture.home.appending(path: ".claude"), withIntermediateDirectories: true)
        try manager.createSymbolicLink(at: fixture.home.appending(path: ".claude/skills"), withDestinationURL: redirected)
        for client in AgentSkills.Client.allCases {
            #expect(fixture.skills.install(for: client) == .inaccessible)
            #expect(fixture.skills.remove(for: client) == .inaccessible)
        }
        #expect(try manager.contentsOfDirectory(atPath: redirected.path).isEmpty)
    }

    @Test func missingSkillOrHelperCreatesNoLink() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let unbundled = AgentSkills(home: fixture.home, source: nil)
        #expect(unbundled.install(for: .codex) == .missingSkill)
        try FileManager.default.removeItem(at: fixture.source.appending(path: "scripts/cull"))
        #expect(fixture.skills.install(for: .claude) == .missingSkill)
        #expect(try FileManager.default.contentsOfDirectory(atPath: fixture.home.path).isEmpty)
    }

    @Test func anIncompleteUpdateCanStillBeUnlinked() throws {
        let fixture = try Fixture()
        defer { fixture.cleanUp() }
        let manager = FileManager.default
        #expect(fixture.skills.install(for: .codex) == .installed)
        try manager.removeItem(at: fixture.source.appending(path: "SKILL.md"))
        #expect(fixture.skills.status(for: .codex) == .brokenLink)
        #expect(fixture.skills.remove(for: .codex) == .missingSkill)
        #expect(try manager.contentsOfDirectory(atPath: fixture.home.appending(path: ".agents/skills").path).isEmpty)
        #expect(manager.fileExists(atPath: fixture.source.appending(path: "scripts/cull").path))
    }

    @MainActor @Test func theSkillSheetBlocksAConcurrentReview() {
        let model = AppModel(receiptStore: nil, preferences: nil)
        model.showingAgentSkills = true
        #expect(!model.canInspect && !model.canScan)
        model.showingAgentSkills = false
        #expect(model.canInspect && model.canScan)
    }
}
