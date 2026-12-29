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
    static let signingAlerts = "signingAlerts"
    static let notified = "deliveredSigningChanges"
    static let log = "keepsLog"
    static let kept = "keptApps"

    static var keptApps: KeptApps { KeptApps(UserDefaults.standard.stringArray(forKey: kept) ?? []) }

    static var keepsLog: Bool { UserDefaults.standard.object(forKey: log) as? Bool ?? true }
}

/// Whether the optional Screen Time history made it into the last scan.
enum HistoryStatus: String, Sendable {
    case off, reading, noAccess, unreadable
}

/// The CLI can use the same evidence as the window without starting its log or reminders.
func discoverApps(usingHistory: Bool) -> ([AppInfo], HistoryStatus) {
    var scanner = AppScanner()
    var status = HistoryStatus.off
    if usingHistory {
        do {
            scanner.history = try UsageHistory.read()
            status = .reading
        } catch UsageHistory.Failure.noAccess {
            status = .noAccess
        } catch {
            status = .unreadable
        }
    }
    return (scanner.discover().filter { !$0.isCull }, status)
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
    var apps: [AppInfo] {
        get { installed }
        set {
            stopSizing()
            display(newValue, eligible: Self.eligible(newValue, policy: policy))
        }
    }
    private var installed: [AppInfo] = []
    @ObservationIgnored private var sizeCache = BundleSizes()
    @ObservationIgnored private(set) var sizeTask: Task<Void, Never>?

    private nonisolated static func eligible(_ apps: [AppInfo], policy: RemovalPolicy) -> Set<URL> {
        Set(apps.lazy.filter { $0.usage != .running && policy.permitsApp($0.url) }.map(\.id))
    }

    /// A size update only affects display. It must never change which copies are selected.
    private func display(_ found: [AppInfo], eligible: Set<URL>? = nil) {
        if let eligible {
            removable = eligible
            selection.formIntersection(eligible)
            selection.subtract(found.filter(isKept).map(\.id))
        }
        installed = found
        inventory = AppInventory(found)
        suggestions = inventory.suggestions(eligible: removable)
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
    var mode = Mode.unused {
        didSet {
            guard oldValue != mode else { return }
            // Leave the disk to signature checks. Keep any sizes already displayed.
            if mode == .security { stopSizing() }
            else { resumeSizing() }
        }
    }
    /// False when the screens are being drawn to image files, where nothing can move.
    var animates = true
    private(set) var started = false
    var showingAgentSkills = false
    var isScanning = false
    var isRemoving = false
    private(set) var isReviewing = false
    var canScan: Bool {
        !isScanning && !isRemoving && !isReviewing && !isInspecting && !showingAgentSkills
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
        nudgeEnabled = preferences?.bool(forKey: Preference.nudge) == true && NotificationJob.reminder.isInstalled
        alertsEnabled = preferences?.bool(forKey: Preference.signingAlerts) == true && NotificationJob.signingAlerts.isInstalled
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
    private(set) var alertsEnabled: Bool
    private(set) var alertsProblem: String?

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
    var signingReviewRequested = false
    var signingReviewID = UUID()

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
        let sorted: [AppInfo]
        switch sort {
        case .name: sorted = shown.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .lastUsed: sorted = shown.sorted { $0.idleSince < $1.idleSince }
        case .size:
            return shown.sorted {
                if $0.hasSize != $1.hasSize { return $0.hasSize }
                if !$0.hasSize || $0.size == $1.size {
                    return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
                }
                return ascending ? $0.size < $1.size : $0.size > $1.size
            }
        }
        return ascending ? sorted : sorted.reversed()
    }

    /// Everything ticked, in the list or on the map, whether or not the list currently shows it.
    var selected: [AppInfo] { apps.filter { selection.contains($0.id) && removable.contains($0.id) && !isKept($0) } }
    // Select all must never silently select the copies inside a group.
    private var selectable: [AppInfo] {
        results.filter { removable.contains($0.id) && !isKept($0) && inventory.copies[$0.id] == nil }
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
        if isScanning && apps.isEmpty { return ("…", "") }
        guard mode == .unused else { return securityFigure }
        let shown = results
        if shown.contains(where: { !$0.hasSize }) {
            return ("\(shown.count)", shown.count == 1 ? "app" : "apps")
        }
        let parts = shown.reduce(0) { $0 + $1.size }.fileSize.split(whereSeparator: \.isWhitespace)
        return (String(parts.first ?? "0"), String(parts.last ?? ""))
    }

    var heroCaption: (lead: String, detail: String) {
        if isScanning && apps.isEmpty { return ("scanning", "your Applications folders") }
        guard mode == .unused else { return securityCaption }
        let shown = results
        let number = shown.count
        let count = number == 1 ? "1 app" : "\(number) apps"
        let lead = shown.contains(where: \.isSizePending) ? "Measuring sizes…" :
            shown.contains(where: { !$0.hasSize }) ? "Some sizes unavailable" : "across \(count)"
        if isSearching {
            return number == 0 ? ("no matches", "in all apps") : (lead, "matching your search in all apps")
        }
        if filter == .all { return (lead, "installed on this Mac") }
        if number == 0 { return ("no suggestions", "for the current cutoff") }
        return (lead, "no use recorded for \(filter.label) or more")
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
        var parts: [String] = []
        if mode == .unused || app.hasSize { parts.append(app.sizeText) }
        parts.append(app.usage == .running ? "in use" : app.lastUsedText().lowercased())
        if mode == .unused, isKept(app) { return "Kept · \(app.sizeText)" }
        if mode == .unused, let copies = inventory.copies[app.id] {
            return "\(copies.count) copies · \(app.sizeText)" + (app.hasSize ? " total" : "")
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
    func start(discover: @escaping @Sendable (Bool) -> ([AppInfo], HistoryStatus) = discoverApps) async {
        started = false
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        log(.opened, "Cull \(version ?? "")")
        if nudgeEnabled { nudgeProblem = NotificationJob.reminder.refresh() }
        if alertsEnabled { alertsProblem = NotificationJob.signingAlerts.refresh() }
        await scan(discover: discover)
        started = true
    }

    func scan(discover: @escaping @Sendable (Bool) -> ([AppInfo], HistoryStatus) = discoverApps) async {
        guard canScan else { return }
        stopSizing()
        stopSecurityCheck()
        checks = [:]
        checkedAt = nil
        historyProblem = nil
        isScanning = true
        let started = ContinuousClock.now
        let wantsHistory = usesHistory
        let (found, status, eligible, cache) = await Task.detached { [policy, sizeCache] in
            let (apps, status) = discover(wantsHistory)
            var cache = sizeCache
            return (cache.reuse(in: apps), status, Self.eligible(apps, policy: policy), cache)
        }.value
        isScanning = false
        guard !Task.isCancelled else { return }
        if wantsHistory != usesHistory {
            await scan(discover: discover)
            return
        }
        display(found, eligible: eligible)
        sizeCache = cache
        resumeSizing()
        Icons.keep(Set(apps.map(\.url)))
        receipts = receipts.filter(\.canRestore)
        if let lastRemoval {
            let available = lastRemoval.receipts.filter(receipts.contains)
            self.lastRemoval = available.isEmpty ? nil : Removal(receipts: available)
        }
        historyStatus = status
        if mode == .security { startSecurityCheck() }
        let took = (ContinuousClock.now - started).formatted(.units(allowed: [.milliseconds], width: .abbreviated))
        log(.scan, "Found \(apps.count) apps in \(took), Screen Time history \(historyState)")
    }

    private func resumeSizing() {
        guard mode == .unused, !isScanning, !isRemoving, sizeTask == nil,
              installed.contains(where: \.isSizePending) else { return }
        let found = installed
        sizeTask = Task(priority: .utility) { [weak self, sizeCache] in
            var cache = sizeCache
            let result = await cache.finish(found, progress: { [weak self] partial, current in
                await self?.showSizes(partial, cache: current)
            })
            guard !Task.isCancelled, let self, let result else { return }
            self.sizeTask = nil
            self.showSizes(result, cache: cache)
        }
    }

    private func showSizes(_ partial: [AppInfo], cache: BundleSizes) {
        guard !Task.isCancelled else { return }
        sizeCache = cache
        display(partial)
    }

    private func stopSizing() {
        sizeTask?.cancel()
        sizeTask = nil
    }

    /// Builds the plan for the current selection and opens the review sheet.
    func review(only target: AppInspection? = nil, handoff: ReviewHandoff? = nil) async {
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
        let plan = await Task.detached { [policy] in
            RemovalPlan.review(targets, installed: installed, policy: policy)
        }.value
        // A Keep decision or selection change can arrive while the disk scan is in flight.
        guard !Task.isCancelled, apps.elementsEqual(installed, by: { $0.matchesMetadata(of: $1) }),
              target != nil || selected.map(\.id) == targets.map(\.id),
              !plan.entries.contains(where: { isKept($0.app) }) else { return }
        if let handoff {
            guard handoff.isPreparing, targets.count == 1, let target, handoff.request.matches(target.app),
                  target.canReview(in: apps, policy: policy), !isWelcoming else { return }
        }
        self.plan = plan
        let items = plan.includedCount
        log(.review, "\(targets.map(\.name).joined(separator: ", ")): \(plan.totalBytes.fileSize) including \(items) related \(items == 1 ? "item" : "items")")
    }

    func remove(_ plan: RemovalPlan) async {
        guard receiptStore != nil, !isRemoving, !isScanning, !isReviewing, !plan.entries.isEmpty,
              let original = self.plan, original.id == plan.id else { return }
        // Discard the entire stale plan. Its shared-file decisions depend on every target.
        guard original.entries.map(\.app) == plan.entries.map(\.app),
              original.entries.map({ $0.items.map(\.id) }) == plan.entries.map({ $0.items.map(\.id) }),
              plan.entries.allSatisfy({ entry in
                  !isKept(entry.app) && removable.contains(entry.id)
                      && apps.contains { $0.matchesMetadata(of: entry.app) }
              }) else {
            self.plan = nil
            return
        }
        isRemoving = true
        stopSizing()
        // A copy, update or new shared file may have appeared while the review was open.
        let current = await Task.detached { plan.stillMatches(AppScanner().discover()) }.value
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
            await Task.detached { plan.canMoveFiles(afterRemovingApps: AppScanner().discover()) }.value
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
        guard preferences != nil else { return }
        let job = NotificationJob.reminder
        nudgeProblem = isOn ? await job.enable() : job.disable()
        if nudgeProblem == nil { nudgeEnabled = isOn }
        preferences?.set(nudgeEnabled, forKey: Preference.nudge)
        log(.setting, nudgeProblem.map { "Monthly reminder. \($0)" }
            ?? "Monthly reminder turned \(nudgeEnabled ? "on" : "off")")
    }

    func setSigningAlerts(_ isOn: Bool) async {
        guard let preferences else { return }
        let job = NotificationJob.signingAlerts
        alertsProblem = isOn ? await job.enable() : job.disable()
        if alertsProblem == nil {
            alertsEnabled = isOn
            preferences.set(isOn, forKey: Preference.signingAlerts)
            if !isOn { preferences.removeObject(forKey: Preference.notified) }
        }
        log(.setting, alertsProblem ?? "Daily signing alerts turned \(alertsEnabled ? "on" : "off")")
    }

    /// Swaps in a made-up Mac with every option as it is on a first launch, for pictures.
    func stage(_ apps: [AppInfo]) {
        sizeCache = BundleSizes()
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
        alertsEnabled = false
        alertsProblem = nil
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
