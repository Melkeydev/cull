import CullCore
import SwiftUI

enum Mode {
    case unused, security
}

/// How long an app must have gone unused to count: where the cut rests on the timeline.
struct IdleFilter: Identifiable, Hashable {
    let days: Int
    let label: String
    var id: Int { days }

    static let all = IdleFilter(days: 0, label: "All apps")
    static let halfYear = IdleFilter(days: 180, label: "6 months")
    static let year = IdleFilter(days: 365, label: "1 year")

    /// Every place the cut can rest, nearest first.
    static let stops = [
        all, IdleFilter(days: 7, label: "1 week"), IdleFilter(days: 14, label: "2 weeks"),
        IdleFilter(days: 30, label: "1 month"), IdleFilter(days: 60, label: "2 months"),
        IdleFilter(days: 90, label: "3 months"), halfYear, IdleFilter(days: 270, label: "9 months"), year,
        IdleFilter(days: 548, label: "18 months"), IdleFilter(days: 730, label: "2 years"),
    ]
    /// The stops named along the axis.
    static let ticks = stops.filter { [0, 7, 30, 90, 180, 365, 730].contains($0.days) }
}

enum SortKey {
    case name, lastUsed, size
}

/// The choices that stay off until the user turns them on, and the log, which is kept until
/// they turn it off.
enum Preference {
    static let history = "usesHistory"
    static let nudge = "monthlyReminder"
    static let log = "keepsLog"
    static let kept = "keptApps"

    static var keptApps: KeptApps { KeptApps(UserDefaults.standard.stringArray(forKey: kept) ?? []) }

    static var keepsLog: Bool { UserDefaults.standard.object(forKey: log) as? Bool ?? true }
}

/// Whether the optional Screen Time history made it into the last scan.
enum HistoryStatus: Equatable {
    case off, reading, noAccess, unreadable
}

/// The removal that just happened, kept on screen so it can be undone in one click.
struct Removal {
    let receipts: [Receipt]
    var count: Int { receipts.count }
    var bytes: Int64 { receipts.reduce(0) { $0 + $1.bytes } }
}

@MainActor @Observable
final class AppModel {
    /// Keep every path for review and shared-file checks, even when the timeline shows one icon.
    var apps: [AppInfo] = [] {
        didSet {
            inventory = AppInventory(apps)
            // Discovery reaches beyond the folders eligible for removal. Check again when moving.
            removable = Set(apps.filter { $0.usage != .running && policy.permitsApp($0.url) }.map(\.id))
            suggestions = inventory.suggestions(eligible: removable)
            selection.formIntersection(removable)
            selection.subtract(apps.filter(isKept).map(\.id))
        }
    }
    private(set) var inventory = AppInventory([])
    private(set) var removable: Set<URL> = []
    private(set) var suggestions: [AppInfo] = []
    var inspectingCopies: AppInfo?
    var inspection: AppInspection?
    var inspectionProblem: String?
    var isInspecting = false
    var timelineApps: [AppInfo] {
        if mode == .security { return inventory.apps }
        if isSearching { return results }
        return filter == .all ? inventory.apps : availableApps
    }
    var mode = Mode.unused
    /// False when the screens are being drawn to image files, where nothing can move.
    var animates = true
    var isScanning = false
    var isRemoving = false
    private(set) var isReviewing = false
    var canScan: Bool {
        !isScanning && !isRemoving && !isReviewing && !isInspecting
            && plan == nil && inspection == nil && inspectingCopies == nil && detail == nil
    }
    var filter = IdleFilter.halfYear
    var search = ""
    var selection: Set<AppInfo.ID> = []
    var sort = SortKey.size
    var ascending = false
    var plan: RemovalPlan?
    var outcome: String?
    /// What a failed undo left in the Trash, so the message can offer to show it there.
    private(set) var stranded: [URL] = []
    /// The app under the pointer, in the map or the list, so each can light up the other.
    var hovered: AppInfo.ID?
    /// The first launch goes straight to the apps. The tour is available from Help.
    var isWelcoming = false

    // Undo
    var lastRemoval: Removal?
    /// Every past removal that can still be put back.
    var receipts: [Receipt]
    private let receiptStore: ReceiptStore?
    let policy: RemovalPolicy

    /// Tests and demo pictures can use their own storage, with no access to real preferences.
    init(receiptStore: ReceiptStore? = ReceiptStore(), preferences: UserDefaults? = .standard,
         policy: RemovalPolicy = RemovalPolicy()) {
        self.policy = policy
        self.receiptStore = receiptStore
        self.preferences = preferences
        receipts = receiptStore?.load().filter(\.canRestore) ?? []
        keptApps = KeptApps(preferences?.stringArray(forKey: Preference.kept) ?? [])
        usesHistory = preferences?.bool(forKey: Preference.history) ?? false
        nudgeEnabled = preferences?.bool(forKey: Preference.nudge) == true && Nudge.isInstalled
        keepsLog = preferences?.object(forKey: Preference.log) as? Bool ?? true
        activity = preferences == nil ? nil : ActivityLog()
    }

    // Options
    private var preferences: UserDefaults?
    private(set) var keptApps: KeptApps
    private(set) var usesHistory: Bool
    private(set) var historyStatus = HistoryStatus.off
    private(set) var nudgeEnabled: Bool
    private(set) var nudgeProblem: String?

    // Activity log
    private(set) var keepsLog: Bool
    /// Where what Cull does is written down. Nil when the screens are only being timed.
    var activity: ActivityLog?
    /// The latest of the log, for its panel. Read from the file when the panel opens.
    private(set) var logEntries: [ActivityLog.Entry] = []

    // Security
    var checks: [URL: TrustCheck] = [:]
    var checkedAt: Date?
    var historyProblem: String?
    var detail: AppInfo?
    var securityTask: Task<Void, Never>?

    var availableApps: [AppInfo] { inventory.apps.filter { !isKept($0) } }
    var kept: [AppInfo] { inventory.apps.filter(isKept) }

    func isKept(_ app: AppInfo) -> Bool { keptApps.contains(app) }

    func setKept(_ kept: Bool, for app: AppInfo) {
        guard !isRemoving else { return }
        keptApps.set(kept, for: app)
        preferences?.set(keptApps.storedKeys, forKey: Preference.kept)
        guard kept else { return }
        // A group can have several selected paths, including ones hidden by the current filter.
        selection.subtract(apps.filter(isKept).map(\.id))
        if plan?.entries.contains(where: { isKept($0.app) }) == true { plan = nil }
        hovered = nil
    }

    var isSearching: Bool { !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func isCandidate(_ app: AppInfo) -> Bool {
        if filter == .all { return !isKept(app) }
        guard !isKept(app), app.idleDays() >= filter.days else { return false }
        return inventory.copies[app.id]?.contains { removable.contains($0.id) } ?? removable.contains(app.id)
    }

    var idle: [AppInfo] { suggestions.filter(isCandidate) }

    /// Typing a name temporarily looks beyond the cutoff. Clearing it restores the last view.
    var results: [AppInfo] {
        if isSearching { return inventory.matching(search) }
        return filter == .all ? inventory.apps : idle
    }

    var visible: [AppInfo] {
        let shown = results
        let sorted = switch sort {
        case .name: shown.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .lastUsed: shown.sorted { $0.idleSince < $1.idleSince }
        case .size: shown.sorted { $0.size < $1.size }
        }
        return ascending ? sorted : sorted.reversed()
    }

    /// Everything ticked, in the list or on the map, whether or not the list currently shows it.
    var selected: [AppInfo] { apps.filter { selection.contains($0.id) && removable.contains($0.id) && !isKept($0) } }
    // Select all must never silently select the copies inside a group.
    private var selectable: [AppInfo] {
        visible.filter { removable.contains($0.id) && !isKept($0) && inventory.copies[$0.id] == nil }
    }
    var hiddenCount: Int {
        let shown = Set(results.flatMap { (inventory.copies[$0.id] ?? [$0]).map(\.id) })
        return selection.subtracting(shown).count
    }

    var allSelected: Bool {
        let choices = selectable
        return !choices.isEmpty && choices.allSatisfy { selection.contains($0.id) }
    }

    func isSelected(_ app: AppInfo) -> Bool {
        guard !isKept(app) else { return false }
        if let copies = inventory.copies[app.id] { return copies.contains { selection.contains($0.id) } }
        return selection.contains(app.id)
    }

    /// The headline figure. Unused: what the idle apps take up, as ("13", "GB"). Security: how
    /// many apps need review.
    var heroFigure: (value: String, unit: String) {
        guard mode == .unused else { return securityFigure }
        let parts = results.reduce(0) { $0 + $1.size }.fileSize.split(whereSeparator: \.isWhitespace)
        return (String(parts.first ?? "0"), String(parts.last ?? ""))
    }

    var heroCaption: (lead: String, detail: String) {
        if isScanning && apps.isEmpty { return ("scanning", "your Applications folders") }
        guard mode == .unused else { return securityCaption }
        let number = results.count
        let count = number == 1 ? "1 app" : "\(number) apps"
        if isSearching {
            return number == 0 ? ("no matches", "in all apps") : ("across \(count)", "matching your search in all apps")
        }
        if filter == .all { return ("across \(count)", "installed on this Mac") }
        if number == 0 { return ("no suggestions", "for the current cutoff") }
        return ("across \(count)", "no use recorded for \(filter.label) or more")
    }

    /// The list's order in words.
    var sortDescription: String {
        switch (sort, ascending) {
        case (.name, true): "A to Z"
        case (.name, false): "Z to A"
        case (.lastUsed, true): "longest unused first"
        case (.lastUsed, false): "most recent first"
        case (.size, true): "smallest first"
        case (.size, false): "largest first"
        }
    }

    // The timeline

    /// How far an app's icon is crumbled right now. Icons are whole until you point at one; then
    /// it breaks up as far as its age has earned.
    func crumble(_ app: AppInfo) -> Double {
        hovered == app.id ? Dust.dissolve(days: app.idleDays()) : 0
    }

    /// How strongly an app is drawn: the apps the current view is about are at full strength.
    func emphasis(_ app: AppInfo) -> Double {
        if hovered == app.id { return 1 }
        switch mode {
        case .unused: return isSearching || isCandidate(app) || isSelected(app) ? 1 : 0.5
        case .security:
            guard let result = trust(for: app) else { return 0.45 }
            return result.needsReview ? 1 : 0.7
        }
    }

    /// What the timeline says about the app under the pointer.
    func note(for app: AppInfo) -> String {
        var parts = [app.size.fileSize, app.usage == .running ? "in use" : app.lastUsedText().lowercased()]
        if mode == .unused, isKept(app) { return "Kept · \(app.size.fileSize)" }
        if mode == .unused, let copies = inventory.copies[app.id] {
            return "\(copies.count) copies · \(app.size.fileSize) total"
        }
        if let place = app.place { parts.append("in \(place)") }
        if let check = trust(for: app) { parts.append(check.displayLabel(grouped: inventory.copies[app.id] != nil)) }
        return parts.joined(separator: " · ")
    }

    // What the top bar says about each feature

    var undoState: String {
        receipts.isEmpty ? "nothing yet" : receipts.count == 1 ? "1 app" : "\(receipts.count) apps"
    }

    var historyState: String {
        guard usesHistory else { return "off" }
        return switch historyStatus {
        case .noAccess: "needs access"
        case .unreadable: "unavailable"
        default: "on"
        }
    }

    func sort(by key: SortKey) {
        if sort == key {
            ascending.toggle()
        } else {
            sort = key
            ascending = key != .size
        }
    }

    /// A read-only row still has something useful to show.
    func activate(_ app: AppInfo) {
        if inventory.copies[app.id] == nil && (!removable.contains(app.id) || isKept(app)) {
            inspect([app.url])
        } else {
            toggle(app)
        }
    }

    func toggle(_ app: AppInfo) {
        if inventory.copies[app.id] != nil {
            inspectingCopies = app
            return
        }
        toggleCopy(app)
    }

    func toggleCopy(_ app: AppInfo) {
        guard removable.contains(app.id), !isKept(app) else { return }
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
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        log(.opened, "Cull \(version ?? "")")
        if nudgeEnabled { Nudge.refresh() }
        await scan()
    }

    func scan() async {
        guard canScan else { return }
        stopSecurityCheck()
        checks = [:]
        checkedAt = nil
        historyProblem = nil
        isScanning = true
        let started = ContinuousClock.now
        let wantsHistory = usesHistory
        let (found, status) = await Task.detached { () -> ([AppInfo], HistoryStatus) in
            var scanner = AppScanner()
            var status = HistoryStatus.off
            if wantsHistory {
                do {
                    scanner.history = try UsageHistory.read()
                    status = .reading
                } catch UsageHistory.Failure.noAccess {
                    status = .noAccess
                } catch {
                    status = .unreadable
                }
            }
            return (scanner.scan(), status)
        }.value
        apps = found.filter { !$0.isCull }
        Icons.keep(Set(apps.map(\.url)))
        receipts = receipts.filter(\.canRestore)
        if let lastRemoval {
            let available = lastRemoval.receipts.filter(receipts.contains)
            self.lastRemoval = available.isEmpty ? nil : Removal(receipts: available)
        }
        isScanning = false
        if wantsHistory != usesHistory {
            await scan()
            return
        }
        historyStatus = status
        if mode == .security { startSecurityCheck() }
        let took = (ContinuousClock.now - started).formatted(.units(allowed: [.milliseconds], width: .abbreviated))
        log(.scan, "\(apps.count) apps in \(took), Screen Time history \(historyState)")
    }

    /// Builds the plan for the current selection and opens the review sheet.
    func review(only target: AppInspection? = nil) async {
        guard canScan, !isWelcoming else { return }
        let targets: [AppInfo]
        if let target {
            guard !isKept(target.app), target.canReview(in: apps, policy: policy),
                  let app = apps.first(where: { $0.id == target.id }) else { return }
            targets = [app]
        } else {
            targets = selected
        }
        guard !targets.isEmpty else { return }
        isReviewing = true
        defer { isReviewing = false }
        let installed = apps
        let finder = LeftoverFinder(userLibrary: policy.userLibrary, systemLibrary: policy.systemLibrary)
        let entries = await Task.detached {
            let leftovers = finder.find(for: targets, installed: installed)
            let found = targets.map { leftovers[$0.url] ?? [] }
            var sizes = DiskSize.of(found.flatMap { $0.map(\.url) })[...]
            return zip(targets, found).map { app, items in
                defer { sizes = sizes.dropFirst(items.count) }
                return RemovalPlan.Entry(app: app, items: zip(items, sizes).map { RemovalPlan.Item(leftover: $0, size: $1) })
            }
        }.value
        // A Keep decision or selection change can arrive while the disk scan is in flight.
        guard !Task.isCancelled, apps == installed, target != nil || selected == targets,
              !entries.contains(where: { isKept($0.app) }) else { return }
        let plan = RemovalPlan(entries: entries)
        self.plan = plan
        let items = entries.reduce(0) { $0 + $1.items.count }
        log(.review, "\(targets.map(\.name).joined(separator: ", ")): \(plan.totalBytes.fileSize) in apps, \(items) optional \(items == 1 ? "item" : "items")")
    }

    func remove(_ plan: RemovalPlan) async {
        guard receiptStore != nil, !isRemoving, !isScanning, !isReviewing, !plan.entries.isEmpty,
              let original = self.plan, original.id == plan.id else { return }
        // Discard the entire stale plan. Its shared-file decisions depend on every target.
        guard original.entries.map(\.app) == plan.entries.map(\.app),
              original.entries.map({ $0.items.map(\.id) }) == plan.entries.map({ $0.items.map(\.id) }),
              plan.entries.allSatisfy({ !isKept($0.app) && apps.contains($0.app) && removable.contains($0.id) }) else {
            self.plan = nil
            return
        }
        isRemoving = true
        // A copy, update or new shared file may have appeared while the review was open.
        let current = await Task.detached { plan.stillMatches(AppScanner().scan()) }.value
        guard current else {
            isRemoving = false
            self.plan = nil
            selection = []
            stranded = []
            outcome = "An app or its files changed during review. Nothing moved. Review the updated list and try again."
            log(.problem, "Stopped a removal because the selection changed on disk.")
            await scan()
            return
        }
        let report = await Remover(policy: policy).remove(plan.requests) {
            await Task.detached { plan.canMoveFiles(afterRemovingApps: AppScanner().scan()) }.value
        }
        isRemoving = false
        self.plan = nil

        // A cancelled prompt or a failed data move may have left most of the selection in place.
        let moved = report.receipts
        if !moved.isEmpty {
            lastRemoval = Removal(receipts: moved)
            keep(moved + receipts)
        }
        if !report.failed.isEmpty {
            stranded = []
            outcome = report.failed.sorted { $0.key.path < $1.key.path }
                .map { "\($0.key.lastPathComponent): \($0.value)" }.joined(separator: "\n")
        }
        for receipt in moved {
            log(.removed, "\(receipt.appName), \(receipt.bytes.fileSize), moved to the Trash")
        }
        for item in report.receipts.flatMap(\.items) {
            log(.moved, "\(item.original.path) → \(item.trashed.path)")
        }
        log(problems: report.failed)
        await scan()
    }

    /// Puts removed apps and their files back where they were.
    func restore(_ targets: [Receipt]) async {
        guard receiptStore != nil, canScan, !targets.isEmpty,
              targets.allSatisfy({ !$0.requiresManualRestore && receipts.contains($0) }) else { return }
        isRemoving = true
        var problems: [String] = []
        var left: [URL] = []
        for receipt in targets {
            let failed = await Remover(policy: policy).restore(receipt)
            if !failed.isEmpty { left += receipt.locationsInTrash(under: policy) }
            problems += failed.sorted { $0.key.path < $1.key.path }.map { "\($0.key.lastPathComponent): \($0.value)" }
            let back = receipt.items.count - failed.count
            log(.restored, "\(receipt.appName), \(back) of \(receipt.items.count) \(receipt.items.count == 1 ? "item" : "items") back where \(back == 1 ? "it was" : "they were")")
            log(problems: failed)
        }
        isRemoving = false
        lastRemoval = nil
        keep(receipts)
        stranded = left
        if !problems.isEmpty {
            let wayOut = "Some items are still in the Trash. Check them in Finder before choosing Put Back."
            outcome = problems.joined(separator: "\n") + (stranded.isEmpty ? "" : "\n\n" + wayOut)
        }
        await scan()
    }

    /// Drops receipts that can no longer be put back: restored already, or the Trash was emptied.
    private func keep(_ all: [Receipt]) {
        receipts = all.filter(\.canRestore)
        receiptStore?.save(receipts)
    }

    func setUsesHistory(_ isOn: Bool) async {
        usesHistory = isOn
        preferences?.set(isOn, forKey: Preference.history)
        log(.setting, "Screen Time history turned \(isOn ? "on" : "off")")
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
        preferences?.set(nudgeEnabled, forKey: Preference.nudge)
        log(.setting, nudgeProblem.map { "Monthly reminder could not be turned on. \($0)" }
            ?? "Monthly reminder turned \(nudgeEnabled ? "on" : "off")")
    }

    /// Swaps in a made-up Mac with every option as it is on a first launch, for pictures.
    func stage(_ apps: [AppInfo]) {
        preferences = nil
        keptApps = KeptApps()
        self.apps = apps
        receipts = []
        lastRemoval = nil
        checks = [:]
        checkedAt = nil
        usesHistory = false
        historyStatus = .off
        nudgeEnabled = false
        nudgeProblem = nil
        keepsLog = true
    }

    // The activity log

    /// Writes one line to the log, unless it has been turned off.
    func log(_ event: ActivityLog.Event, _ detail: String) {
        if keepsLog { activity?.record(event, detail) }
    }

    func log(problems: [URL: String]) {
        for (url, reason) in problems.sorted(by: { $0.key.path < $1.key.path }) {
            log(.problem, "\(url.path): \(reason)")
        }
    }

    /// Turning the log off is the last thing it records, so the gap that follows explains itself.
    func setKeepsLog(_ isOn: Bool) {
        if !isOn { log(.setting, "Activity log turned off") }
        keepsLog = isOn
        preferences?.set(isOn, forKey: Preference.log)
        if isOn { log(.setting, "Activity log turned on") }
        readLog()
    }

    func readLog() {
        logEntries = activity?.recent(200) ?? []
    }

    func clearLog() {
        activity?.clear()
        readLog()
    }
}
