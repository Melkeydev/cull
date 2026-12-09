import CullCore
import SwiftUI

enum Mode {
    case unused, security
}

enum IdleFilter: Int, CaseIterable, Identifiable {
    case month = 30, quarter = 90, halfYear = 180, year = 365, all = 0

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .month: "1 month"
        case .quarter: "3 months"
        case .halfYear: "6 months"
        case .year: "1 year"
        case .all: "All apps"
        }
    }
}

enum SortKey {
    case name, lastUsed, size
}

/// The choices that stay off until the user turns them on.
enum Preference {
    static let history = "usesHistory"
    static let nudge = "monthlyReminder"
    static let securityConsent = "securityConsent"
}

/// Whether the optional Screen Time history made it into the last scan.
enum HistoryStatus: Equatable {
    case off, reading(Int), noAccess, unreadable
}

/// What the review sheet shows: each app about to be removed and the files that go with it.
struct RemovalPlan: Identifiable {
    struct Item: Identifiable {
        let leftover: Leftover
        let size: Int64
        var isIncluded = true
        var id: URL { leftover.url }
    }

    struct Entry: Identifiable {
        let app: AppInfo
        var items: [Item]
        var id: URL { app.url }
    }

    let id = UUID()
    var entries: [Entry]

    var totalBytes: Int64 { requests.reduce(0) { $0 + $1.bytes } }
    var needsPassword: Bool {
        entries.contains { $0.app.needsAdmin || $0.items.contains { $0.isIncluded && $0.leftover.isSystem } }
    }
    var requests: [RemovalRequest] {
        entries.map { entry in
            let kept = entry.items.filter(\.isIncluded)
            return RemovalRequest(
                app: entry.app.url, name: entry.app.name,
                bytes: entry.app.size + kept.reduce(0) { $0 + $1.size }, leftovers: kept.map(\.leftover.url))
        }
    }
}

/// The removal that just happened, kept on screen so it can be undone in one click.
struct Removal {
    let count: Int
    let bytes: Int64
    let receipts: [Receipt]
}

@MainActor @Observable
final class AppModel {
    var apps: [AppInfo] = []
    var mode = Mode.unused
    var isScanning = false
    var isRemoving = false
    var filter = IdleFilter.halfYear
    var search = ""
    var selection: Set<AppInfo.ID> = []
    var sort = SortKey.lastUsed
    var ascending = true
    var plan: RemovalPlan?
    var outcome: String?
    /// The app under the pointer, in the map or the list, so each can light up the other.
    var hovered: AppInfo.ID?

    // Undo
    var lastRemoval: Removal?
    /// Every past removal that can still be put back.
    var receipts = ReceiptStore().load().filter(\.canRestore)

    // Options
    private(set) var usesHistory = UserDefaults.standard.bool(forKey: Preference.history)
    private(set) var historyStatus = HistoryStatus.off
    private(set) var nudgeEnabled = UserDefaults.standard.bool(forKey: Preference.nudge) && Nudge.isInstalled
    private(set) var nudgeProblem: String?

    // Security
    var cache = SecurityCache.load()
    var securityFailed: Set<URL> = []
    /// How many apps the running check has finished; nil when no check is running.
    var securityProgress: Int?
    var securityTotal = 0
    var isAskingConsent = false
    /// The app whose vulnerabilities are open in a sheet.
    var detail: AppInfo?
    var securityTask: Task<Void, Never>?

    /// Whether the app has been idle for at least the chosen time.
    func isCandidate(_ app: AppInfo) -> Bool {
        filter == .all || app.idleDays() >= filter.rawValue
    }

    var idle: [AppInfo] { apps.filter(isCandidate) }

    /// The rows on screen: `idle`, narrowed by the search and sorted.
    var visible: [AppInfo] {
        let shown = idle.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
        let sorted = switch sort {
        case .name: shown.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .lastUsed: shown.sorted { $0.idleSince < $1.idleSince }
        case .size: shown.sorted { $0.size < $1.size }
        }
        return ascending ? sorted : sorted.reversed()
    }

    /// Everything ticked, in the list or on the map, whether or not the list currently shows it.
    var selected: [AppInfo] { apps.filter { selection.contains($0.id) } }
    private var selectable: [AppInfo] { visible.filter { $0.usage != .running } }
    var allSelected: Bool { !selectable.isEmpty && selectable.allSatisfy { selection.contains($0.id) } }

    /// The headline figure. Unused: what the idle apps take up, as ("13", "GB"). Security: how
    /// many apps have a known vulnerability.
    var heroFigure: (value: String, unit: String) {
        guard mode == .unused else { return securityFigure }
        let parts = idle.reduce(0) { $0 + $1.size }.fileSize.split(separator: " ")
        return (String(parts.first ?? "0"), String(parts.last ?? ""))
    }

    var heroCaption: (lead: String, detail: String) {
        if isScanning && apps.isEmpty { return ("scanning", "your Applications folders") }
        guard mode == .unused else { return securityCaption }
        let count = idle.count == 1 ? "1 app" : "\(idle.count) apps"
        if filter == .all { return ("across \(count)", "installed on this Mac") }
        return ("sitting in \(count)", "you have not used for \(filter.label) or more")
    }

    func sort(by key: SortKey) {
        if sort == key {
            ascending.toggle()
        } else {
            sort = key
            ascending = key != .size
        }
    }

    func toggle(_ app: AppInfo) {
        guard app.usage != .running else { return }
        if selection.remove(app.id) == nil { selection.insert(app.id) }
    }

    func toggleAll() {
        if allSelected {
            selection.subtract(selectable.map(\.id))
        } else {
            selection.formUnion(selectable.map(\.id))
        }
    }

    /// Once per launch, before the first scan.
    func start() async {
        if nudgeEnabled { Nudge.refresh() }
        await scan()
    }

    func scan() async {
        isScanning = true
        let wantsHistory = usesHistory
        let (found, status) = await Task.detached { () -> ([AppInfo], HistoryStatus) in
            var scanner = AppScanner()
            var status = HistoryStatus.off
            if wantsHistory {
                do {
                    scanner.history = try UsageHistory.read()
                    status = .reading(scanner.history.count)
                } catch UsageHistory.Failure.noAccess {
                    status = .noAccess
                } catch {
                    status = .unreadable
                }
            }
            return (scanner.scan(), status)
        }.value
        apps = found.filter { $0.url != Bundle.main.bundleURL }
        historyStatus = status
        selection.formIntersection(apps.map(\.id))
        isScanning = false
    }

    /// Builds the plan for the current selection and opens the review sheet.
    func review() async {
        let targets = selected
        let installed = apps
        let entries = await Task.detached {
            let leftovers = LeftoverFinder().find(for: targets, installed: installed)
            return targets.map { app in
                RemovalPlan.Entry(app: app, items: (leftovers[app.url] ?? []).map {
                    RemovalPlan.Item(leftover: $0, size: DiskSize.of($0.url))
                })
            }
        }.value
        plan = RemovalPlan(entries: entries)
    }

    func remove(_ plan: RemovalPlan) async {
        isRemoving = true
        let requests = plan.requests
        let report = await Remover().remove(requests)
        isRemoving = false
        self.plan = nil

        let gone = requests.filter { report.removed.contains($0.app) }
        if !gone.isEmpty {
            lastRemoval = Removal(count: gone.count, bytes: gone.reduce(0) { $0 + $1.bytes }, receipts: report.receipts)
        }
        keep(report.receipts + receipts)
        if !report.failed.isEmpty {
            outcome = report.failed.sorted { $0.key.path < $1.key.path }
                .map { "\($0.key.lastPathComponent): \($0.value)" }.joined(separator: "\n")
        }
        await scan()
    }

    /// Puts removed apps and their files back where they were.
    func restore(_ targets: [Receipt]) async {
        isRemoving = true
        var problems: [String] = []
        for receipt in targets {
            let failed = await Remover().restore(receipt)
            problems += failed.sorted { $0.key.path < $1.key.path }.map { "\($0.key.lastPathComponent): \($0.value)" }
        }
        isRemoving = false
        lastRemoval = nil
        keep(receipts)
        if !problems.isEmpty { outcome = problems.joined(separator: "\n") }
        await scan()
    }

    /// Drops receipts that can no longer be put back: restored already, or the Trash was emptied.
    private func keep(_ all: [Receipt]) {
        receipts = all.filter(\.canRestore)
        ReceiptStore().save(receipts)
    }

    func setUsesHistory(_ isOn: Bool) async {
        usesHistory = isOn
        UserDefaults.standard.set(isOn, forKey: Preference.history)
        await scan()
    }

    func setNudge(_ isOn: Bool) async {
        if isOn {
            nudgeProblem = await Nudge.enable()
            nudgeEnabled = nudgeProblem == nil
        } else {
            Nudge.disable()
            nudgeProblem = nil
            nudgeEnabled = false
        }
        UserDefaults.standard.set(nudgeEnabled, forKey: Preference.nudge)
    }
}
