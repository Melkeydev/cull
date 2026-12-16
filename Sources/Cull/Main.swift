import CullCore
import SwiftUI

@main
enum Main {
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        switch arguments.first {
        case "--list":
            printInventory()
        case "--plan":
            printPlan(for: Set(arguments.dropFirst().map { $0.lowercased() }))
        case "--security":
            let names = Set(arguments.dropFirst().map { $0.lowercased() })
            Task {
                await printSecurity(for: names)
                exit(0)
            }
            dispatchMain()
        case "--nudge":
            Task {
                await Nudge.run()
                exit(0)
            }
            dispatchMain()
        case "--selftest":
            Task {
                exit(await SelfTest.run() ? 0 : 1)
            }
            dispatchMain()
        case "--selftest-finder":
            Task {
                exit(await SelfTest.runFinder() ? 0 : 1)
            }
            dispatchMain()
        case "--bench":
            Theme.registerFonts()
            Bench.run()
        case "--snapshot":
            Theme.registerFonts()
            Snapshot.run(into: URL(filePath: arguments.dropFirst().first ?? "."), isDemo: arguments.contains("--demo"))
        default:
            Theme.registerFonts()
            CullApp.main()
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

    /// `Cull --plan Name…`: what removing those apps would move to the Trash. Read-only.
    static func printPlan(for names: Set<String>) {
        let installed = AppScanner().scan()
        let targets = installed.filter { names.contains($0.name.lowercased()) }
        let leftovers = LeftoverFinder().find(for: targets, installed: installed)
        for app in targets {
            print("\(app.url.path)  \(app.size.fileSize)")
            for leftover in leftovers[app.url] ?? [] {
                print("    \(leftover.url.path)  \(DiskSize.of(leftover.url).fileSize)")
            }
        }
    }

    /// `Cull --security [Name…]`: looks the named apps, or every app the database covers, up
    /// against known vulnerabilities. Sends product names to nvd.nist.gov; changes nothing.
    static func printSecurity(for names: Set<String>) async {
        let apps = AppScanner().scan()
        let targets = SecurityScanner.checkable(apps).filter { names.isEmpty || names.contains($0.name.lowercased()) }
        print("Checking \(targets.count) of \(apps.count) apps against nvd.nist.gov")
        let report = await SecurityScanner().scan(targets)
        for app in targets {
            let title = "\(pad(app.name, 22)) \(pad(app.version ?? "", 16))"
            guard report.checked.contains(app.url) else {
                print("\(title) lookup failed")
                continue
            }
            guard let advisory = report.advisories[app.url] else {
                print("\(title) no known vulnerabilities")
                continue
            }
            let fix = advisory.fixedIn.map { ", update to \($0) or later" } ?? ""
            print("\(title) \(advisory.vulnerabilities.count) known, worst \(advisory.worst.label.lowercased())\(fix)")
            for vulnerability in advisory.vulnerabilities.prefix(8) {
                let fixed = vulnerability.fixedIn.map { "fixed in \($0)" } ?? "no fix listed"
                print("    \(pad(vulnerability.id, 16)) \(pad(vulnerability.severity.label, 9)) \(fixed)")
            }
        }
    }

    private static func pad(_ text: String, _ width: Int) -> String {
        text.padding(toLength: max(width, text.count), withPad: " ", startingAt: 0)
    }
}

struct CullApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("Cull", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 940, minHeight: 600)
                .task { await model.start() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1100, height: 720)
        .commands {
            CommandGroup(after: .newItem) {
                Button("Rescan") { Task { await model.scan() } }
                    .keyboardShortcut("r")
                    .disabled(model.isScanning)
            }
        }
    }
}

extension AppInfo {
    var isCull: Bool {
        url == Bundle.main.bundleURL || bundleID?.lowercased() == "dev.melkey.cull"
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
        case .never: return "Never"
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
            installed.map { "Never opened, here since \($0.formatted(.dateTime.month(.abbreviated).year()))" }
                ?? "Never opened"
        }
    }

    /// The evidence as the list's second line, where the "last used" column already says "Never".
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
        case .never: "There is no record of this app being opened and it has never saved any settings. The date is the older of when it was added to this Mac and when its bundle last changed."
        }
    }
}
