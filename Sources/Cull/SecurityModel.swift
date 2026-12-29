import CullCore
import SwiftUI

extension AppModel {
    var canOpenSigningAlert: Bool {
        signingReviewRequested && started && canInspect && outcome == nil && inspectionProblem == nil
    }

    func openSigningAlert(discover: @escaping @Sendable (Bool) -> ([AppInfo], HistoryStatus) = discoverApps) async {
        guard canOpenSigningAlert else { return }
        signingReviewRequested = false
        // A prior search or scroll position could otherwise hide the warning.
        signingReviewID = UUID()
        mode = .security
        await scan(discover: discover)
    }

    /// Search affects the list alone. Keep checking all copies and keep every warning on the timeline.
    func securityResults(matching query: String) -> [AppInfo] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return inventory.apps }
        let names = Set(inventory.matching(text).map(\.id))
        return inventory.apps.filter { app in
            names.contains(app.id) || (inventory.copies[app.id] ?? [app]).contains { copy in
                guard let signer = checks[copy.id]?.signer else { return false }
                return signer.name.localizedStandardContains(text) || signer.team.localizedStandardContains(text)
            }
        }
    }

    /// A single warning on the timeline opens the details for every copy, including the one flagged.
    func trust(for app: AppInfo) -> TrustCheck? {
        guard let copies = inventory.copies[app.id] else { return checks[app.id] }
        let results = copies.compactMap { checks[$0.id] }
        guard let highest = results.max(by: { $0.reviewPriority < $1.reviewPriority }) else { return nil }
        return highest.needsReview || results.count == copies.count ? highest : nil
    }

    var reviewCount: Int { inventory.apps.filter { trust(for: $0)?.needsReview == true }.count }
    var checking: Bool { securityTask != nil }

    var securityFigure: (value: String, unit: String) {
        if checking { return ("\(checks.count)", "of \(apps.count)") }
        let count = checks.isEmpty ? inventory.apps.count : reviewCount
        return ("\(count)", count == 1 ? "app" : "apps")
    }

    var securityCaption: (lead: String, detail: String) {
        if checking { return ("signatures checked", "Checking each copy on this Mac") }
        if let checkedAt {
            return ("to review", "Checked \(checkedAt.formatted(.relative(presentation: .named)))")
        }
        if !checks.isEmpty { return ("to review so far", "Stopped after \(checks.count) of \(apps.count) checks") }
        return ("on this Mac", "Check who signed each app")
    }

    var securityState: String? {
        if checking { return "checking" }
        if checkedAt == nil { return checks.isEmpty ? nil : "partial" }
        return reviewCount == 0 ? "checked" : nil
    }

    func openSecurity() {
        mode = .security
        if checks.isEmpty { startSecurityCheck() }
    }

    func startSecurityCheck() {
        guard !checking, !isScanning, !apps.isEmpty else { return }
        let targets = apps
        checks = [:]
        checkedAt = nil
        historyProblem = nil
        log(.security, "Local signing check started for \(targets.count) app bundles")
        securityTask = Task {
            guard !Task.isCancelled else { return }
            let history = await Task.detached { try? SigningHistory.load() }.value
            guard !Task.isCancelled else { return }
            if history == nil { historyProblem = "Couldn’t read signing history. Signer changes are unavailable." }
            await TrustScanner.scanBatches(targets, history: history ?? SigningHistory()) { batch in
                await self.record(batch)
            }
            guard !Task.isCancelled else { return }
            checkedAt = .now
            securityTask = nil
            log(.security, "Checked \(checks.count) signatures locally, \(reviewCount) apps to review")
            if var history {
                history.record(checks)
                do { try history.save() }
                catch SigningHistory.Conflict.history { historyProblem = "Signing history changed. Check again." }
                catch { historyProblem = "Couldn’t save signing history for the next check." }
            }
        }
    }

    func rememberSigner(_ shown: TrustCheck, for url: URL) {
        guard !checking, !isScanning, checkedAt != nil, historyProblem == nil,
              checks[url] == shown, shown.changed, apps.contains(where: { $0.id == url }) else { return }
        securityTask = Task {
            defer { if !Task.isCancelled { securityTask = nil } }
            do {
                let confirmed = try await SigningHistory.remember(shown, for: url)
                guard !Task.isCancelled else { return }
                checks[url] = confirmed
            } catch {
                guard !Task.isCancelled else { return }
                switch error {
                case SigningHistory.Conflict.app: historyProblem = "Couldn’t verify the same team. Check again."
                case SigningHistory.Conflict.history: historyProblem = "Signing history changed. Check again."
                default: historyProblem = "Couldn’t save the new signing team. Check again."
                }
            }
        }
    }

    private func record(_ results: [URL: TrustCheck]) {
        guard !Task.isCancelled else { return }
        checks.merge(results) { _, latest in latest }
    }

    func stopSecurityCheck() {
        guard let task = securityTask else { return }
        task.cancel()
        securityTask = nil
        log(.security, "Stopped after \(checks.count) local signature checks")
    }
}
