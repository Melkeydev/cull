import Foundation
import Testing
@testable import CullCore

@Suite struct UsageTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func daysAgo(_ days: Double) -> Date { now.addingTimeInterval(-days * 86_400) }

    @Test func runningBeatsEveryDate() {
        #expect(Usage.resolve(isRunning: true, opened: daysAgo(900), activity: nil, now: now) == .running)
    }

    @Test func newerActivityOverridesAStaleOpenRecord() {
        #expect(Usage.resolve(isRunning: false, opened: daysAgo(400), activity: daysAgo(3), now: now) == .activity(daysAgo(3)))
        #expect(Usage.resolve(isRunning: false, opened: daysAgo(3), activity: daysAgo(400), now: now) == .opened(daysAgo(3)))
    }

    @Test func noEvidenceMeansNeverAndFutureDatesAreIgnored() {
        #expect(Usage.resolve(isRunning: false, opened: nil, activity: nil, now: now) == .never)
        #expect(Usage.resolve(isRunning: false, opened: daysAgo(-5), activity: nil, now: now) == .never)
    }

    @Test func neverOpenedAppsAreIdleSinceInstall() {
        let fresh = AppInfo(url: URL(filePath: "/Applications/A.app"), name: "A", bundleID: nil, installed: daysAgo(2))
        let old = AppInfo(url: URL(filePath: "/Applications/B.app"), name: "B", bundleID: nil, installed: daysAgo(500))
        let running = AppInfo(url: URL(filePath: "/Applications/C.app"), name: "C", bundleID: nil, usage: .running)
        #expect(fresh.idleDays(now: now) == 2)
        #expect(old.idleDays(now: now) == 500)
        #expect(running.idleDays(now: now) == 0)
    }
}

@Suite struct ScannerTests {
    @Test func keepsSeparateAppsWithTheSameNameAndSkipsEmptyBundles() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try FileManager.default.createDirectory(at: box.apps.appending(path: "Empty.app/Contents/MacOS"), withIntermediateDirectories: true)
        try box.makeApp("Suite/Tool.app", bundleID: "com.acme.tool")
        try box.makeApp("Tool.app", bundleID: "com.other.tool")
        let scanned = AppScanner(roots: [box.apps], userLibrary: box.userLibrary).scan()
        #expect(scanned.count == 2)
        let missingID = [box.app("One", id: nil), box.app("Two", id: nil), box.app("Three", id: ""), box.app("Four", id: "")]
        let inventory = AppInventory(scanned + missingID)
        #expect(inventory.apps.count == 6)
        #expect(inventory.copies.isEmpty)
    }

    @Test func aRunningCopyKeepsTheGroupActiveAndOriginalSizesStayIntact() throws {
        let old = AppInfo(url: URL(filePath: "/Applications/Tool.app"), name: "Tool", bundleID: "com.acme.tool", size: 123)
        let active = AppInfo(url: URL(filePath: "/Applications/Other/Tool.app"), name: "Tool", bundleID: "com.acme.tool",
                             size: 77, usage: .running)
        let inventory = AppInventory([old, active])
        #expect(inventory.apps.map(\.usage) == [.running])
        #expect(inventory.apps.map(\.size) == [200])
        #expect(inventory.copies[active.id] == [active, old])
        #expect(AppInventory([active, old]).apps == inventory.apps)
    }

    @Test func findsAppsHoweverDeepAndSkipsWhatIsPartOfSomethingElse() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let top = try box.makeApp("Top.app", bundleID: "com.acme.top")
        try box.makeApp("Suite/Inner.app", bundleID: "com.acme.inner")
        try box.makeApp("Suite/Deeper/Deepest/Deep.app", bundleID: "com.acme.deep")
        // Placed in the folder on its own, a program with no window is still an app to list.
        try box.makeApp("Agent.app", bundleID: "com.acme.agent", isBackgroundOnly: true)
        // Filed beside another app, it is that app's helper.
        try box.makeApp("Suite/Utils/Reporter.app", bundleID: "com.acme.reporter", isBackgroundOnly: true)
        try box.makeApp("Installer.bundle/Inside.app", bundleID: "com.acme.inside")
        try box.makeApp(".staging/Staged.app", bundleID: "com.acme.staged")
        try box.makeApp("Top.app/Contents/Helpers/Helper.app", bundleID: "com.acme.top.helper")
        try FileManager.default.createSymbolicLink(at: box.apps.appending(path: "Link.app"), withDestinationURL: top)

        let apps = AppScanner(roots: [box.apps], userLibrary: box.userLibrary).scan()
        #expect(Set(apps.map(\.name)) == ["Top", "Inner", "Deep", "Agent"])
        let found = try #require(apps.first { $0.name == "Top" })
        #expect(found.bundleID == "com.acme.top")
        #expect(found.version == "1.2")
        #expect(found.size > 0)
        #expect(!found.needsAdmin)
    }

    @Test func anAppFoundElsewhereMustStandOnItsOwn() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        func make(_ relativePath: String) throws -> String {
            let url = box.root.appending(path: relativePath)
            try FileManager.default.createDirectory(at: url.appending(path: "Contents"), withIntermediateDirectories: true)
            return url.path
        }
        let finder = AppFinder(roots: [box.apps], searchesEverywhere: false, libraries: [box.userLibrary, box.systemLibrary])

        let loose = try #require(finder.standsAlone(try make("Downloads/Loose.app")))
        #expect(!loose.isInstalled && !loose.isTopLevel)
        let onAnotherDisk = try #require(finder.standsAlone(try make("Disk/Applications/Games/Game.app")))
        #expect(onAnotherDisk.isInstalled && !onAnotherDisk.isTopLevel)
        #expect(try #require(finder.standsAlone(try make("Applications/Direct.app"))).isTopLevel)

        #expect(finder.standsAlone(try make("Home/Library/Application Support/Steam/Game.app")) == nil)
        #expect(finder.standsAlone(try make("Downloads/.Trash/Gone.app")) == nil)
        #expect(finder.standsAlone(try make("Downloads/Setup.bundle/Inner.app")) == nil)
        #expect(finder.standsAlone(try make("Downloads/Outer.app/Contents/Helper.app")) == nil)
        #expect(finder.standsAlone(box.root.appending(path: "Downloads/Missing.app").path) == nil)
        let link = box.root.appending(path: "Downloads/Link.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: URL(filePath: loose.url.path))
        #expect(finder.standsAlone(link.path) == nil)
        #expect(finder.standsAlone("/System/Applications/Calculator.app") == nil)
    }

    @Test func stateFilesCountAsActivityWhenSpotlightHasNoRecord() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.makeApp("Quiet.app", bundleID: "com.acme.quiet")
        try box.makeApp("Busy.app", bundleID: "com.acme.busy")
        let saved = Date(timeIntervalSince1970: 1_700_000_000)
        try box.touch("Preferences/com.acme.busy.plist", in: box.userLibrary, modified: saved)

        let apps = AppScanner(roots: [box.apps], userLibrary: box.userLibrary).scan()
        #expect(apps.first { $0.name == "Quiet" }?.usage == .never)
        #expect(apps.first { $0.name == "Busy" }?.usage == .activity(saved))
    }
}

@Suite struct LeftoverTests {
    func names(_ leftovers: [Leftover]?) -> Set<String> {
        Set((leftovers ?? []).map { "\($0.category)/\($0.url.lastPathComponent)" })
    }

    @Test func claimsIdentifierAndNameMatchesInBothLibraries() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = box.app("Widget Pro", id: "com.acme.WidgetPro")
        for path in [
            "Preferences/com.acme.WidgetPro.plist", "Preferences/ByHost/com.acme.WidgetPro.ABC123.plist",
            "Caches/com.acme.widgetpro/data", "Containers/com.acme.WidgetPro.Extension/x",
            "Saved Application State/com.acme.WidgetPro.savedState/w", "Application Support/Widget Pro/db",
            "Group Containers/group.com.acme.WidgetPro/x", "Group Containers/AB12CD34EF.com.acme.WidgetPro/x",
            "LaunchAgents/com.acme.WidgetPro.agent.plist",
        ] { try box.touch(path, in: box.userLibrary) }
        try box.touch("LaunchDaemons/com.acme.WidgetPro.daemon.plist", in: box.systemLibrary)

        let found = box.finder.find(for: [app], installed: [app])[app.url]
        #expect(names(found) == [
            "Preferences/com.acme.WidgetPro.plist", "Preferences/ByHost/com.acme.WidgetPro.ABC123.plist",
            "Caches/com.acme.widgetpro", "Containers/com.acme.WidgetPro.Extension",
            "Saved Application State/com.acme.WidgetPro.savedState", "Application Support/Widget Pro",
            "Group Containers/group.com.acme.WidgetPro", "Group Containers/AB12CD34EF.com.acme.WidgetPro",
            "LaunchAgents/com.acme.WidgetPro.agent.plist", "LaunchDaemons/com.acme.WidgetPro.daemon.plist",
        ])
        #expect(found?.first { $0.category == "LaunchDaemons" }?.isSystem == true)
    }

    @Test func leavesLookalikesAndSharedVendorDataAlone() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = box.app("Widget", id: "com.acme.widget")
        for path in [
            "Preferences/com.acme.widgets.plist",        // different app, shared prefix without a dot
            "Preferences/com.acme.plist",                // vendor-wide
            "Application Support/Widget Factory/x",      // name is only a substring
            "Application Support/Acme/Widget/x",         // nested under a vendor folder
            "Group Containers/group.com.acme.suite/x",   // shared by the vendor's apps
            "Group Containers/shared.com.acme.widget/x",
            "Group Containers/lowercase1.com.acme.widget/x",
            "Containers/org.other.com.acme.widget/x",
        ] { try box.touch(path, in: box.userLibrary) }

        #expect(box.finder.find(for: [app], installed: [app]).isEmpty)
    }

    @Test func dataOwnedByAnAppThatStaysInstalledIsKept() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = box.app("Editor", id: "com.acme.editor")
        let sibling = box.app("Editor Insiders", id: "com.acme.editor.insiders", bundleName: "Editor")
        let twin = box.app("Editor Copy", id: "com.acme.editor")
        try box.touch("Preferences/com.acme.editor.plist", in: box.userLibrary)
        try box.touch("Preferences/com.acme.editor.insiders.plist", in: box.userLibrary)
        try box.touch("Containers/com.acme.editor.insiders.helper/x", in: box.userLibrary)
        try box.touch("Application Support/Editor/x", in: box.userLibrary)

        // The sibling extends the identifier and shares the display name.
        let withSibling = box.finder.find(for: [app], installed: [app, sibling])[app.url]
        #expect(names(withSibling) == ["Preferences/com.acme.editor.plist"])

        // A second copy with the same identifier shares everything.
        #expect(box.finder.find(for: [app], installed: [app, twin]).isEmpty)

        // Removing both copies together releases the data, claimed once.
        let both = box.finder.find(for: [app, twin], installed: [app, twin])
        #expect(both.values.flatMap { $0 }.count == 4)
    }

    @Test func keepsFilesWhenNamesAndIdentifiersOverlap() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let editor = box.app("org.example.Reader", id: "org.example.editor", bundleName: "org.example.reader.sync")
        let reader = box.app("Reader", id: "org.example.reader", bundleName: "org.example.EDITOR")
        let both = [editor, reader]
        try box.touch("Preferences/org.example.reader.plist", in: box.userLibrary)
        try box.touch("Application Support/org.example.Reader.Sync/store", in: box.userLibrary)
        try box.touch("Caches/org.example.Editor/file", in: box.systemLibrary)
        try box.touch("Preferences/org.example.editor.plist", in: box.userLibrary)

        #expect(box.finder.find(for: [editor], installed: both).isEmpty)
        #expect(box.finder.find(for: [reader], installed: both).isEmpty)
        let released = box.finder.find(for: both, installed: both).values.flatMap { $0 }
        #expect(released.count == 4)
        #expect(Set(released.map(\.url)).count == 4)
    }

    @Test func aRemainingParentProtectsItsIdentifierExtensions() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let parent = box.app("Studio", id: "com.example.Studio")
        let child = box.app("Studio Reader", id: "com.example.studio.reader")
        let vendor = box.app("Vendor", id: "com.example")
        for path in [
            "Preferences/com.example.studio.reader.plist", "Caches/com.example.studio.reader.sync/file",
            "Group Containers/group.com.example.studio.reader/file",
            "Group Containers/AB12CD34EF.com.example.studio.reader/file",
            "Application Support/Studio Reader/file",
        ] { try box.touch(path, in: box.userLibrary) }

        let shared = box.finder.find(for: [child], installed: [child, parent])
        #expect(names(shared[child.url]) == ["Application Support/Studio Reader"])
        let unrelated = box.finder.find(for: [child], installed: [child, vendor])
        #expect(unrelated[child.url]?.count == 5)
    }

    @Test func aLibraryCategoryItselfIsNeverAnAppFile() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = box.app("ByHost", id: "com.example.byhost")
        let own = try box.touch("Preferences/ByHost/com.example.byhost.ABC.plist", in: box.userLibrary)
        try box.touch("Preferences/ByHost/org.other.editor.ABC.plist", in: box.userLibrary)
        try box.touch("Preferences/ByHost/org.other.editor.ABC.plist", in: box.systemLibrary)

        let found = box.finder.find(for: [app], installed: [app])
        #expect(found[app.url]?.map(\.url) == [own])
    }

    @Test func malformedIdentifiersAndGenericNamesMatchNothing() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        try box.touch("Preferences/x.plist", in: box.userLibrary)
        try box.touch("Application Support/Helper/x", in: box.userLibrary)
        try box.touch("Caches/com.acme.tool/x", in: box.userLibrary)
        let apps = [
            box.app("Helper", id: ""), box.app("Go", id: "../Preferences"), box.app("Up", id: "noDots"),
            box.app("Vendor", id: "com.acme"),   // must not claim com.acme.tool by prefix
        ]
        for app in apps {
            #expect(box.finder.find(for: [app], installed: apps).isEmpty, "\(app.name)")
        }
        #expect(!Matcher.isReverseDNS("com..acme"))
        #expect(!Matcher.isReverseDNS("com.acme/../x"))
        #expect(Matcher.isReverseDNS("us.zoom.xos"))
    }
}

@Suite struct RemovalTests {
    @Test func policyAllowsOnlyAppsAndLibraryEntries() throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let policy = box.policy
        #expect(policy.permitsApp(box.apps.appending(path: "A.app")))
        #expect(policy.permitsApp(box.apps.appending(path: "Suite/A.app")))
        #expect(!policy.permitsApp(box.apps.appending(path: "A.app/Contents/Helpers/B.app")))
        #expect(!policy.permitsApp(box.apps.appending(path: "a/b/C.app")))
        #expect(!policy.permitsApp(box.apps))
        #expect(!policy.permitsApp(box.apps.appending(path: "Suite")))
        #expect(!policy.permitsApp(box.apps.appending(path: "../Elsewhere/A.app")))
        #expect(!policy.permitsApp(URL(filePath: "/System/Applications/Mail.app")))

        #expect(policy.permitsLeftover(box.userLibrary.appending(path: "Preferences/com.acme.a.plist")))
        #expect(policy.permitsLeftover(box.userLibrary.appending(path: "Preferences/ByHost/com.acme.a.X.plist")))
        #expect(policy.permitsLeftover(box.systemLibrary.appending(path: "LaunchDaemons/com.acme.a.plist")))
        #expect(!policy.permitsLeftover(box.userLibrary))
        #expect(!policy.permitsLeftover(box.userLibrary.appending(path: "Preferences")))
        #expect(!policy.permitsLeftover(box.userLibrary.appending(path: "Preferences/ByHost")))
        #expect(!policy.permitsLeftover(box.userLibrary.appending(path: "Keychains/login.keychain-db")))
        #expect(!policy.permitsLeftover(box.userLibrary.appending(path: "Caches/com.acme.a/inner/file")))
        #expect(!policy.permitsLeftover(box.userLibrary.appending(path: "Preferences/../../Documents/taxes.pdf")))
        #expect(!policy.permitsLeftover(box.systemLibrary.appending(path: "Containers/com.acme.a")))
        #expect(!policy.permitsLeftover(box.root.appending(path: "Home/Documents/file")))
    }

    @Test func removesAppThenItsLeftovers() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let app = try box.makeApp("Gone.app", bundleID: "com.acme.gone")
        let prefs = try box.touch("Preferences/com.acme.gone.plist", in: box.userLibrary)
        let stray = try box.touch("Home/Documents/notes.txt", in: box.root)
        let remover = Remover(policy: box.policy, trasher: FakeTrasher(in: box), runningBundles: { [] })

        let report = await remover.remove([RemovalRequest(app: app, leftovers: [prefs, stray, prefs])])
        #expect(Set(report.removed) == [app, prefs])
        #expect(report.failed.keys.map(\.self) == [stray])
        #expect(!FileManager.default.fileExists(atPath: app.path))
        #expect(!FileManager.default.fileExists(atPath: prefs.path))
        #expect(FileManager.default.fileExists(atPath: stray.path))
    }

    @Test func keepsDataWhenTheAppCouldNotBeRemovedOrIsRunning() async throws {
        let box = try Sandbox()
        defer { box.cleanUp() }
        let stuck = try box.makeApp("Stuck.app", bundleID: "com.acme.stuck")
        let stuckPrefs = try box.touch("Preferences/com.acme.stuck.plist", in: box.userLibrary)
        let live = try box.makeApp("Live.app", bundleID: "com.acme.live")
        let livePrefs = try box.touch("Preferences/com.acme.live.plist", in: box.userLibrary)
        let remover = Remover(
            policy: box.policy,
            trasher: FakeTrasher(in: box, refuse: [stuck]),
            runningBundles: { [live.path] })

        let report = await remover.remove([
            RemovalRequest(app: stuck, leftovers: [stuckPrefs]),
            RemovalRequest(app: live, leftovers: [livePrefs]),
        ])
        #expect(report.removed.isEmpty)
        #expect(Set(report.failed.keys) == [stuck, live])
        for url in [stuck, stuckPrefs, live, livePrefs] {
            #expect(FileManager.default.fileExists(atPath: url.path))
        }
    }
}
