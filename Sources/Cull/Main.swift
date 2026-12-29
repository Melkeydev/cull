import CullCore
import SwiftUI

@main
enum Main {
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        switch arguments {
        case []:
            Theme.registerFonts()
            CullApp.main()
        case ["--nudge"]:
            Task {
                await Nudge.run()
                exit(0)
            }
            dispatchMain()
        case ["--check-signers"]:
            Task(priority: .background) {
                await SigningMonitor.run()
                exit(0)
            }
            dispatchMain()
        case ["--selftest"]:
            Task {
                exit(await SelfTest.run() ? 0 : 1)
            }
            dispatchMain()
        case ["--selftest-finder"]:
            Task {
                exit(await SelfTest.runFinder() ? 0 : 1)
            }
            dispatchMain()
        case ["--bench"]:
            Theme.registerFonts()
            Bench.run()
        case ["--snapshot"],
             _ where arguments.first == "--snapshot" && (2...3).contains(arguments.count)
                 && !arguments[1].hasPrefix("-") && (arguments.count == 2 || arguments.last == "--demo"):
            Theme.registerFonts()
            Snapshot.run(into: URL(filePath: arguments.dropFirst().first ?? "."), isDemo: arguments.contains("--demo"))
        default:
            Task { exit(await CLI.execute(arguments)) }
            dispatchMain()
        }
    }

    /// `Cull --list`: the scan as text, least recently used first. Read-only.
    static func printInventory() {
        for app in AppScanner().scan().sorted(by: { $0.idleSince < $1.idleSince }) {
            let size = app.size.fileSize
            let flags = [app.place.map { "in \($0)" }, app.isAppStore ? "App Store" : nil, app.needsAdmin ? "needs password" : nil]
                .compactMap { $0 }.joined(separator: ", ")
            print("\(pad(app.name, 28)) \(pad(app.lastUsedText(), 14)) \(pad(app.basisText, 26)) \(pad(size, 10)) \(flags)")
        }
    }

    /// Read-only preview for every named copy, including the files checked in Review.
    static func printPlan(for names: Set<String>) {
        let installed = AppScanner().discover()
        let matched = installed.filter { !$0.isCull && names.contains($0.name.lowercased()) }
        let kept = Preference.keptApps
        let policy = RemovalPolicy()
        let targets = matched.filter { !kept.contains($0) && $0.usage != .running && policy.permitsApp($0.url) }
        let leftovers = LeftoverFinder().find(for: targets, installed: installed)
        for app in matched {
            if !targets.contains(app) {
                let reason = kept.contains(app) ? "Kept" : app.usage == .running ? "Running" : "Outside removal folders"
                print("\(app.url.path)  \(reason)")
                continue
            }
            print("\(app.url.path)  \(app.measuringIfNeeded().size.fileSize)  App")
            for leftover in leftovers[app.url] ?? [] {
                print("    Included  \(leftover.url.path)  \(DiskSize.of(leftover.url).fileSize)")
            }
        }
    }

    /// The same read-only check as a Finder drop. It also works on an unopened download.
    static func printInspection(of url: URL) throws {
        let installed = AppScanner().discover().filter { !$0.isCull }
        let target = try AppInspection.resolve([url], in: installed)
        let sizes = target.sizes(in: installed)
        let history = try? SigningHistory.load()
        let result = TrustCheck.inspect(target.id, previous: history?[target.id])
        print("\(target.id.path)  \(result.label)")
        print("    App  \(sizes.bundle.fileSize)")
        if target.listed {
            print("    Caches  \(sizes.caches.fileSize)  Other files  \(sizes.other.fileSize)")
            print("    Last used  \(target.app.lastUsedText())  \(target.app.basisText)")
        }
        if let signer = result.signer {
            let suffix = result.signature == .apple ? "" : " · \(signer.team)"
            print("    Signed by  \(signer.name)\(suffix)")
        }
        if let previous = result.previous, result.changed { print("    Previously  \(previous.name) · \(previous.team)") }
        print("    Notarization  \(result.notarizationText)")
        if result.needsReview { print("    \(result.explanation)") }
        if history == nil { print("    Signing history unavailable.") }
    }

    /// Read-only local verification. Only the window records a new signing history.
    static func printSecurity(for names: Set<String>) async {
        let apps = AppScanner().discover().filter { names.isEmpty || names.contains($0.name.lowercased()) }
        let history = (try? SigningHistory.load()) ?? SigningHistory()
        await TrustScanner.scan(apps, history: history) { url, check in
            print("\(url.path)  \(check.label)")
            if let signer = check.signer { print("    \(signer.name) · \(signer.team)") }
            if let previous = check.previous, check.changed { print("    Previously \(previous.name) · \(previous.team)") }
            print("    Notarization  \(check.notarizationText)")
            if let error = check.error { print("    \(error)") }
        }
    }

    private static func pad(_ text: String, _ width: Int) -> String {
        text.padding(toLength: max(width, text.count), withPad: " ", startingAt: 0)
    }
}

struct CullApp: App {
    @State private var model: AppModel

    init() {
        let initial = AppModel()
        _model = State(initialValue: initial)
        SigningNotificationDelegate.shared.connect(initial)
    }

    var body: some Scene {
        Window(CullBuild.current.name, id: "main") {
            ContentView(model: model)
                .frame(minWidth: 940, minHeight: 600)
                .task { await model.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1100, height: 720)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Install Cull Skill…") { model.showingAgentSkills = true }
                    .disabled(!model.canInspect || model.outcome != nil || model.inspectionProblem != nil)
                // Hand this page to the browser only when requested. No update checks at launch.
                Button("View Latest Release on GitHub…") {
                    NSWorkspace.shared.open(URL(string: "https://github.com/Melkeydev/cull/releases/latest")!)
                }
            }
            CommandGroup(after: .newItem) {
                Button("Inspect App…") { model.chooseApp() }
                    .keyboardShortcut("o")
                    .disabled(!model.canInspect)
                Button("Rescan") { Task { await model.scan() } }
                    .keyboardShortcut("r")
                    .disabled(!model.canScan)
            }
        }
    }
}

extension AppInfo {
    var sizeText: String {
        if isSizePending { return "Measuring…" }
        return hasSize ? size.fileSize : "Unknown"
    }

    var screenTimeText: String? {
        guard let recentUse else { return nil }
        if recentUse < 60 { return "<1 min" }
        return Duration.seconds(recentUse).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    /// When the app was last used, as a reader would say it.
    func lastUsedText(now: Date = .now) -> String {
        switch usage {
        case .running: return "In use"
        case .never: return "Unknown"
        case .opened(let date), .activity(let date):
            let days = Int(now.timeIntervalSince(date) / 86_400)
            switch days {
            case ..<1: return "Today"
            case 1: return "Yesterday"
            case ..<60: return "\(days) days ago"
            case ..<730: return "\(days / 30) months ago"
            default: return "\(days / 365) years ago"
            }
        }
    }

    /// The evidence behind `lastUsedText`.
    var basisText: String {
        switch usage {
        case .running: "Running process"
        case .opened:
            screenTimeText.map { "Screen Time, \($0) lately" } ?? "Open record"
        case .activity: "File activity"
        case .never:
            installed.map { "No record, here since \($0.formatted(.dateTime.month(.abbreviated).year()))" }
                ?? "No record"
        }
    }

    /// The evidence as the list's second line, where the "last used" column already says "Unknown".
    var evidenceText: String {
        if let time = screenTimeText { return "Screen Time · \(time)" }
        let prefix = place.map { "\($0) · " } ?? ""
        guard usage == .never, let installed else { return prefix + basisText }
        return prefix + "Since \(installed.formatted(.dateTime.month(.abbreviated).year()))"
    }

    /// Where the app is kept, when that is not one of the Applications folders: the folder's
    /// name, or the disk's for an app on another disk.
    var place: String? {
        let path = url.path
        if AppScanner.defaultRoots.contains(where: { path.hasPrefix($0.path + "/") }) { return nil }
        let parts = path.split(separator: "/")
        if parts.first == "Volumes", parts.count > 2 { return String(parts[1]) }
        return url.deletingLastPathComponent().lastPathComponent
    }

    var basisExplanation: String {
        switch usage {
        case .running: "A process from this app is running, so it cannot be removed."
        case .opened:
            recentUse == nil
                ? "The last time macOS recorded this app being opened."
                : "From the Mac's Screen Time history, which covers the last few weeks."
        case .activity: "macOS has no newer record of this app being opened. This is the last time the app wrote to its own settings or caches."
        case .never: "Cull found no recent activity or record of this app opening. An estimated installation date is used when available."
        }
    }
}
