import CullCore
import Foundation

/// A single scan, with no live model, log, receipt store or signing-history writes.
struct CLIInventory: Sendable {
    let apps: [AppInfo]
    let kept: KeptApps
    let policy: RemovalPolicy
    let screenTime: HistoryStatus
    let history: SigningHistory?
    let now: Date
    let sample: CLISample?

    init(apps: [AppInfo], kept: KeptApps, policy: RemovalPolicy, screenTime: HistoryStatus,
         history: SigningHistory?, now: Date = .now, sample: CLISample? = nil) {
        self.apps = apps.filter { !$0.isCull }
        self.kept = kept
        self.policy = policy
        self.screenTime = screenTime
        self.history = history
        self.now = now
        self.sample = sample
    }

    static func load(for request: CLIRequest) -> Self {
        if request.demo { return CLISample.inventory() }
        let usesHistory = (request.operation == .list || request.operation == .inspect)
            && UserDefaults.standard.bool(forKey: Preference.history)
        let (apps, status) = discoverApps(usingHistory: usesHistory)
        let checksSignatures = request.operation == .inspect || request.operation == .security || request.withSecurity
        return Self(apps: apps, kept: Preference.keptApps, policy: RemovalPolicy(), screenTime: status,
                    history: checksSignatures ? try? SigningHistory.load() : nil)
    }

    func resolve(_ path: String) throws -> AppInspection {
        if sample != nil {
            guard let app = apps.first(where: { $0.url.path == path }) else { throw CLIProblem.invalidApp }
            return AppInspection(app, listed: true)
        }
        do {
            return try AppInspection.resolve([URL(filePath: path, directoryHint: .isDirectory)], in: apps)
        } catch {
            throw CLIProblem.invalidApp
        }
    }

    func eligibility(_ app: AppInfo) -> AppReport.Eligibility {
        if kept.contains(app) { return .kept }
        if app.usage == .running { return .running }
        if sample == nil && !policy.permitsApp(app.url) { return .outsideApplications }
        return .eligible
    }

    private func describe(_ app: AppInfo, for command: CLIRequest.Operation, paths: Bool,
                          listed: Bool = true, size: Int64? = nil) -> AppReport {
        // A bundle controls its metadata. Don't repeat a path disguised as a version or ID.
        func field(_ value: String?) -> String? {
            guard let value, !value.contains("/"), value.utf8.count <= 256 else { return nil }
            return value
        }
        let includeUsage = listed && (command == .list || command == .inspect)
        return AppReport(name: app.name, bundleID: field(app.bundleID), version: field(app.version),
                         path: paths ? app.url.path : nil, sizeBytes: command == .security ? nil : (size ?? app.size),
                         usage: includeUsage ? UsageReport(app, now: now) : nil,
                         eligibility: listed ? eligibility(app) : .unlisted)
    }

    func list(_ request: CLIRequest,
              inspect: @escaping @Sendable (URL, SigningIdentity?) -> TrustCheck = TrustCheck.inspect
    ) async -> ListReport {
        var inventory = AppInventory(apps)
        var matches = inventory.apps
        var eligible: Set<URL>?
        if let days = request.unusedDays {
            let allowed = Set(apps.filter { eligibility($0) == .eligible }.map(\.id))
            eligible = allowed
            matches = inventory.suggestions(eligible: allowed).filter { $0.idleDays(now: now) >= days }
        }
        if let query = request.search {
            let ids = Set(inventory.matching(query).map(\.id))
            matches = matches.filter { ids.contains($0.id) }
        }
        // A match on one version returns the whole group. Measure the individual bundles,
        // then sum only eligible copies for unused suggestions before filtering by size.
        let candidates = matches.flatMap { inventory.copies[$0.id] ?? [$0] }
        if candidates.contains(where: { $0.sizeState != .known }) {
            inventory = AppInventory(candidates.measuringSizes())
            matches = eligible.map { inventory.suggestions(eligible: $0) } ?? inventory.apps
        }
        if let bytes = request.minBytes { matches = matches.filter { $0.size >= bytes } }
        matches.sort {
            if $0.size != $1.size { return $0.size > $1.size }
            if $0.name != $1.name { return $0.name < $1.name }
            return $0.url.path < $1.url.path
        }
        let page = matches.prefix(request.limit ?? matches.count)
        let targets = request.withSecurity ? page.flatMap { inventory.copies[$0.id] ?? [$0] } : []
        let checks = request.withSecurity ? await verify(targets, inspect: inspect) : nil
        let groups = page.map { summary in
            let copies = inventory.copies[summary.id] ?? [summary]
            let descriptions = copies.map { copy in
                var report = describe(copy, for: .list, paths: request.paths)
                if let checks {
                    report.security = SignatureReport(checks[copy.id] ?? TrustCheck(.unavailable),
                                                      historyAvailable: history != nil)
                }
                return report
            }
            return ListReport.Group(name: summary.name, sizeBytes: summary.size,
                                    usage: UsageReport(summary, now: now), copies: descriptions)
        }
        let incomplete = checks.map { results in
            history == nil || results.count != targets.count || results.values.contains { $0.signature == .unavailable }
        }
        return ListReport(screenTime: screenTime.rawValue, matchedCount: matches.count, apps: groups,
                          incomplete: incomplete, historyAvailable: checks == nil ? nil : history != nil,
                          checkedCount: checks?.count)
    }

    private func hasOtherCopies(_ app: AppInfo) -> Bool {
        guard let id = app.bundleID?.lowercased(), !id.isEmpty else { return false }
        return apps.contains { $0.id != app.id && $0.bundleID?.lowercased() == id }
    }

    func inspect(_ target: AppInspection, paths: Bool) -> InspectionReport {
        let sizes: AppSizes
        let check: TrustCheck
        if let sample {
            sizes = sample.sizes(for: target.app)
            check = sample.check(target.id)
        } else {
            let finder = LeftoverFinder(userLibrary: policy.userLibrary, systemLibrary: policy.systemLibrary)
            sizes = target.sizes(in: apps, finder: finder)
            check = TrustCheck.inspect(target.id, previous: history?[target.id])
        }
        return InspectionReport(
            app: describe(target.app, for: .inspect, paths: paths, listed: target.listed, size: sizes.bundle),
            screenTime: screenTime.rawValue, hasOtherCopies: hasOtherCopies(target.app),
            cacheBytes: target.listed ? sizes.caches : nil, otherBytes: target.listed ? sizes.other : nil,
            totalBytes: sizes.total, security: SignatureReport(check, historyAvailable: history != nil))
    }

    func plan(_ target: AppInspection, paths: Bool) throws -> PlanReport {
        guard target.listed else { throw CLIProblem.notListed }
        let measured = target.app.measuringIfNeeded()
        let app = describe(measured, for: .plan, paths: paths)
        let shared = hasOtherCopies(target.app)
        guard app.eligibility == .eligible else {
            return PlanReport(app: app, hasOtherCopies: shared, files: [], totalBytes: 0, needsPassword: false)
        }
        if let sample {
            return PlanReport(app: app, hasOtherCopies: shared, files: sample.files(for: target.app, paths: paths),
                              totalBytes: sample.sizes(for: target.app).total, needsPassword: target.app.needsAdmin)
        }
        let plan = RemovalPlan.review([measured], installed: apps, policy: policy)
        let items = plan.entries.flatMap(\.items).sorted { $0.id.path < $1.id.path }
        let files = items.map {
            PlanReport.File(category: $0.leftover.category, system: $0.leftover.isSystem,
                            sizeBytes: $0.size, path: paths ? $0.id.path : nil)
        }
        return PlanReport(app: app, hasOtherCopies: shared, files: files, totalBytes: plan.totalBytes,
                          needsPassword: plan.needsPassword)
    }

    /// Collect the bounded scanner's callbacks before filtering so failures cannot disappear
    /// just because the caller asked for one page of warnings.
    private actor Results {
        var values: [URL: TrustCheck] = [:]
        func record(_ batch: [URL: TrustCheck]) { values.merge(batch) { _, latest in latest } }
    }

    private func verify(_ targets: [AppInfo],
                        inspect: @escaping @Sendable (URL, SigningIdentity?) -> TrustCheck
    ) async -> [URL: TrustCheck] {
        let results = Results()
        await TrustScanner.scanBatches(targets, history: history ?? SigningHistory(), inspect: { url, previous in
            sample?.check(url) ?? inspect(url, previous)
        }) { batch in
            await results.record(batch)
        }
        return await results.values
    }

    func security(_ request: CLIRequest,
                  inspect: @escaping @Sendable (URL, SigningIdentity?) -> TrustCheck = TrustCheck.inspect
    ) async throws -> SecurityReport {
        let targets: [AppInfo]
        var listed = true
        if let path = request.path {
            let target = try resolve(path)
            targets = [target.app]
            listed = target.listed
        } else {
            targets = apps.filter { request.names.isEmpty || request.names.contains($0.name.lowercased()) }
        }
        let checks = await verify(targets, inspect: inspect)
        let failed = targets.filter { checks[$0.id]?.signature == .unavailable || checks[$0.id] == nil }.count
        let matches = targets.filter { !request.needsReview || checks[$0.id]?.needsReview != false }.sorted {
            let a = checks[$0.id]?.reviewPriority ?? 1
            let b = checks[$1.id]?.reviewPriority ?? 1
            return a == b ? $0.id.path < $1.id.path : a > b
        }
        let records = matches.prefix(request.limit ?? matches.count).map { app in
            let check = checks[app.id] ?? TrustCheck(.unavailable)
            return SecurityReport.Record(
                app: describe(app, for: .security, paths: request.paths, listed: listed),
                security: SignatureReport(check, historyAvailable: history != nil))
        }
        return SecurityReport(checkedCount: checks.count, unavailableCount: failed,
                              historyAvailable: history != nil, incomplete: history == nil || failed > 0,
                              matchedCount: matches.count, apps: records)
    }
}
