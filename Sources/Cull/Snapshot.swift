import AppKit
import CullCore
import SwiftUI

/// `Cull --snapshot <folder>`: draws the real screens with real scan data into PNG files, without
/// showing a window. Read-only. It exists so the interface can be reviewed where
/// screen capture is not allowed. With `--demo` the apps are invented ones, for pictures that
/// show nobody's Mac.
@MainActor
enum Snapshot {
    static func run(into folder: URL, isDemo: Bool = false) {
        NSApplication.shared.setActivationPolicy(.accessory)
        Task {
            do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
            catch { print(error.localizedDescription); exit(1) }
            let model = isDemo ? AppModel(receiptStore: nil, preferences: nil) : AppModel()
            model.animates = false
            model.isWelcoming = false
            // Never clear an existing log in the chosen output folder.
            let log = ActivityLog(file: FileManager.default.temporaryDirectory.appending(path: "Cull-\(UUID().uuidString).log"))
            model.activity = log
            if isDemo { model.stage(Demo.apps()) } else { await model.scan() }
            await model.sizeTask?.value
            for stop in Welcome.Stop.allCases {
                await draw(Welcome(model: model, stop: stop), CGSize(width: stop == .intro ? 940 : 1100, height: stop == .intro ? 600 : 720),
                           to: folder.appending(path: "tour-\(stop.rawValue)-\(stop.title.lowercased().replacing(" ", with: "-")).png"))
            }
            await draw(Welcome(model: model, stop: .undo, startsPlayed: true), CGSize(width: 1100, height: 720),
                       to: folder.appending(path: "tour-1-undo-removed.png"))
            await draw(Welcome(model: model, stop: .screenTime, startsPlayed: true), CGSize(width: 1100, height: 720),
                       to: folder.appending(path: "tour-2-screen-time-on.png"))
            if isDemo {
                let known = model.apps
                model.apps = known.enumerated().map { index, app in
                    index.isMultiple(of: 2) ? app.withSize(0, source: .pending) : app
                }
                await draw(ContentView(model: model), CGSize(width: 940, height: 600), to: folder.appending(path: "measuring.png"))
                model.apps = known
                await draw(ContentView(model: model), CGSize(width: 1100, height: 720), to: folder.appending(path: "first.png"))
                model.search = "Fathom"
                await draw(ContentView(model: model), CGSize(width: 940, height: 600), to: folder.appending(path: "search.png"))
                model.search = "no match"
                await draw(ContentView(model: model), CGSize(width: 940, height: 600), to: folder.appending(path: "search-empty.png"))
                model.search = ""
            }
            model.selection = Set(model.visible.prefix(4).dropFirst().map(\.id))
            if !isDemo { await model.review() }
            let plan = isDemo ? Demo.plan(for: model.selected) : model.plan ?? RemovalPlan(entries: [])
            model.plan = nil

            let window = CGSize(width: 1100, height: 720)
            await draw(ContentView(model: model), window, to: folder.appending(path: "main.png"))
            // As if the pointer were resting on the largest unused app.
            model.hovered = model.idle.max { $0.size < $1.size }?.id
            await draw(ContentView(model: model), window, to: folder.appending(path: "hover.png"))
            model.hovered = nil
            await draw(ReviewSheet(model: model, plan: plan), CGSize(width: 640, height: 520),
                       titleBar: false, to: folder.appending(path: "review.png"))
            if isDemo, let app = model.apps.first(where: { $0.name == "Studio Reel" }) {
                let cache = Leftover(url: URL.libraryDirectory.appending(path: "Caches/com.example.studioreel"),
                                     category: "Caches", isSystem: false)
                let data = Leftover(url: URL.libraryDirectory.appending(path: "Application Support/Studio Reel"),
                                    category: "Application Support", isSystem: false)
                let files = [RemovalPlan.Item(leftover: cache, size: 724_000_000),
                             RemovalPlan.Item(leftover: data, size: 1_920_000_000)]
                var single = RemovalPlan(entries: [.init(app: app, items: files)])
                await draw(ReviewSheet(model: model, plan: single), CGSize(width: 640, height: 310),
                           titleBar: false, to: folder.appending(path: "review-app.png"))
                single.entries[0].items[1].isIncluded = false
                await draw(ReviewSheet(model: model, plan: single), CGSize(width: 640, height: 310),
                           titleBar: false, to: folder.appending(path: "review-cache.png"))
                single.setAllFilesIncluded(false)
                await draw(ReviewSheet(model: model, plan: single), CGSize(width: 640, height: 310),
                           titleBar: false, to: folder.appending(path: "review-app-only.png"))
            }
            // Running apps sort first here, to show how rows that cannot be removed look.
            model.filter = .all
            model.sort = .lastUsed
            model.ascending = false
            await draw(ContentView(model: model), window, to: folder.appending(path: "all.png"))
            if isDemo, let app = model.visible.first(where: { $0.usage != .running }) {
                model.hovered = app.id
                await draw(ContentView(model: model), window, to: folder.appending(path: "keep-hover.png"))
                model.setKept(true, for: app)
                await draw(ContentView(model: model), window, to: folder.appending(path: "kept.png"))
                await draw(KeptPanel(model: model), CGSize(width: 340, height: 137),
                           titleBar: false, to: folder.appending(path: "kept-panel.png"))
                model.setKept(false, for: app)
            }
            model.filter = .year
            model.sort(by: .size)
            await draw(ContentView(model: model), CGSize(width: 940, height: 600), to: folder.appending(path: "small.png"))
            model.sort(by: .lastUsed)

            // From here on the screens need state that only comes from acting, so it is made up:
            // a removal that can be undone, and example signing results for the demo apps.
            model.filter = .halfYear
            model.selection = []
            let sample = Receipt(appName: "Sample App", bytes: 1_240_000_000, items: [])
            model.receipts = [sample, Receipt(date: .now.addingTimeInterval(-3 * 86_400), appName: "Another App", bytes: 370_000_000, items: [])]
            model.lastRemoval = Removal(receipts: model.receipts)
            await draw(ContentView(model: model), window, to: folder.appending(path: "undo.png"))
            if isDemo {
                model.selection = Set(model.idle.prefix(3).map(\.id))
                model.search = "Draft"
                await draw(ContentView(model: model), CGSize(width: 940, height: 600),
                           to: folder.appending(path: "undo-selection.png"))
                model.mode = .security
                await draw(ContentView(model: model), CGSize(width: 940, height: 600),
                           to: folder.appending(path: "undo-security.png"))
                model.mode = .unused
                model.selection = []
                model.search = ""
            }
            model.lastRemoval = nil
            await draw(HStack(alignment: .top, spacing: 16) {
                OptionPanel(model: model, option: .screenTime)
                OptionPanel(model: model, option: .reminder)
                HistoryPanel(model: model)
            }
            .padding(16).background(Color.black), CGSize(width: 1084, height: 230),
                       titleBar: false, to: folder.appending(path: "panels.png"))
            log.record(.removed, "Sample App, 1.24 GB, moved to the Trash")
            log.record(.moved, "/Applications/Sample App.app → /Users/you/.Trash/Sample App.app")
            log.record(.moved, "/Users/you/Library/Application Support/com.sample.app → /Users/you/.Trash/com.sample.app")
            log.record(.problem, "/Applications/Another App.app: Still running. Quit it first.")
            log.record(.restored, "Sample App, 2 of 2 items back where they were")
            log.record(.setting, "Monthly reminder turned on")
            model.readLog()
            await draw(LogPanel(model: model), CGSize(width: 400, height: 520), titleBar: false, to: folder.appending(path: "log.png"))

            model.mode = .security
            await draw(ContentView(model: model), window, to: folder.appending(path: "security-empty.png"))
            if isDemo {
                let studio = SigningIdentity(team: "DEMO123456", name: "Example Studio")
                let old = SigningIdentity(team: "DEMO456789", name: "Sample Software")
                await draw(OptionPanel(model: model, option: .signingAlerts), CGSize(width: 330, height: 180),
                           titleBar: false, to: folder.appending(path: "signing-alerts.png"))
                for (index, app) in model.apps.enumerated() {
                    model.checks[app.id] = switch index {
                    case 0: TrustCheck(.developerID, signer: studio, previous: old, notarized: true)
                    case 1: TrustCheck(.adHoc)
                    case 2: TrustCheck(.unsigned, previous: studio)
                    default: TrustCheck(.developerID, signer: studio, notarized: index.isMultiple(of: 2))
                    }
                }
                if let app = model.apps.first(where: { $0.name == "Studio Reel" }) {
                    let target = AppInspection(app, listed: true)
                    let check = TrustCheck(.developerID, signer: studio, previous: old, notarized: true)
                    let sizes = AppSizes(bundle: app.size, caches: 724_000_000, other: 1_920_000_000)
                    await draw(InspectAppSheet(model: model, target: target, reviewAfterDismiss: .constant(nil),
                                               sizes: sizes, check: check), CGSize(width: 580, height: 542),
                               titleBar: false, to: folder.appending(path: "inspect.png"))
                    let other = AppInfo(url: URL(filePath: "/Applications/Archive/Studio Reel.app"),
                                        name: app.name, bundleID: app.bundleID, version: "6.1",
                                        size: 3_500_000_000, usage: .opened(.distantPast))
                    model.apps.append(other)
                    await draw(CopiesSheet(model: model, app: app, inspectAfterDismiss: .constant(nil)),
                               CGSize(width: 620, height: 285), titleBar: false, to: folder.appending(path: "copies.png"))
                    model.setKept(true, for: other)
                    await draw(InspectAppSheet(model: model, target: target, reviewAfterDismiss: .constant(nil),
                                               sizes: AppSizes(bundle: app.size), check: check),
                               CGSize(width: 580, height: 542), titleBar: false, to: folder.appending(path: "inspect-kept.png"))
                    model.setKept(false, for: other)
                    model.apps.removeLast()
                }
                model.checkedAt = .now
                await draw(ContentView(model: model), window, to: folder.appending(path: "security.png"))
                if let app = model.apps.first {
                    await draw(TrustSheet(model: model, app: app), CGSize(width: 580, height: 480),
                               titleBar: false, to: folder.appending(path: "signer.png"))
                }
            }
            log.clear()
            exit(0)
        }
        NSApplication.shared.run()
    }

    private static func draw(_ view: some View, _ size: CGSize, titleBar: Bool = true, to url: URL) async {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: titleBar ? [.titled, .fullSizeContentView] : [.borderless], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        try? await Task.sleep(for: .milliseconds(500))
        host.layoutSubtreeIfNeeded()
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }
}
