import CullCore
import SwiftUI

/// The last security check, kept so the answer is on screen at launch without asking the network
/// again. Keyed by bundle identifier and version, so updating an app retires what was known of it.
struct SecurityCache: Codable {
    var checkedAt: Date?
    /// Apps that were looked up and had nothing against them.
    var clear: Set<String> = []
    var advisories: [String: Advisory] = [:]

    static let file = URL.applicationSupportDirectory.appending(path: "Cull/security.json")

    static func key(_ app: AppInfo) -> String? {
        guard let id = app.bundleID, let version = app.version else { return nil }
        return "\(id.lowercased()) \(version)"
    }

    static func load() -> SecurityCache {
        guard let data = try? Data(contentsOf: file) else { return SecurityCache() }
        return (try? JSONDecoder().decode(SecurityCache.self, from: data)) ?? SecurityCache()
    }

    /// Saves what is known about `installed`, forgetting versions that are gone.
    func save(keeping installed: [AppInfo]) {
        let keys = Set(installed.compactMap(Self.key))
        var kept = self
        kept.clear.formIntersection(keys)
        kept.advisories = advisories.filter { keys.contains($0.key) }
        try? FileManager.default.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(kept).write(to: Self.file, options: .atomic)
    }
}

extension AppModel {
    /// The apps the vulnerability database can be asked about.
    var checkable: [AppInfo] { SecurityScanner.checkable(apps) }

    func advisory(for app: AppInfo) -> Advisory? {
        SecurityCache.key(app).flatMap { cache.advisories[$0] }
    }

    /// Looked up at its installed version, whatever the answer was.
    func isChecked(_ app: AppInfo) -> Bool {
        SecurityCache.key(app).map { cache.clear.contains($0) || cache.advisories[$0] != nil } ?? false
    }

    /// Worst first.
    var vulnerable: [AppInfo] {
        apps.compactMap { app in advisory(for: app).map { (app, $0) } }
            .sorted { ($0.1.worst, $0.1.vulnerabilities.count) > ($1.1.worst, $1.1.vulnerabilities.count) }
            .map(\.0)
    }

    var clearApps: [AppInfo] { apps.filter { isChecked($0) && advisory(for: $0) == nil } }

    var securityFigure: (value: String, unit: String) {
        if let done = securityProgress { return ("\(done)", "of \(securityTotal)") }
        if cache.checkedAt == nil { return ("\(checkable.count)", checkable.count == 1 ? "app" : "apps") }
        return ("\(vulnerable.count)", vulnerable.count == 1 ? "app" : "apps")
    }

    var securityCaption: (lead: String, detail: String) {
        if securityProgress != nil {
            return ("apps checked", "one lookup every few seconds, as fast as the database allows")
        }
        guard let checkedAt = cache.checkedAt else {
            return ("can be checked", "against the public record of known vulnerabilities")
        }
        let checked = apps.filter(isChecked).count
        let when = checkedAt.formatted(.relative(presentation: .named))
        return (
            vulnerable.count == 1 ? "has a known vulnerability" : "have known vulnerabilities",
            "of \(checked) checked \(when)"
        )
    }

    var securityState: String? {
        if let done = securityProgress { return "checking \(done) of \(securityTotal)" }
        if cache.checkedAt == nil { return "not checked" }
        return vulnerable.isEmpty ? "all clear" : nil
    }

    /// What the first check asks permission for.
    var consentText: String {
        let lookups = checkable.reduce(0) { $0 + KnownProducts.products(for: $1).count }
        let minutes = max(1, Int((Double(lookups) * 1.4 * 6.5 / 60).rounded(.up)))
        return """
            Cull will ask the US National Vulnerability Database (nvd.nist.gov) about \(checkable.count) of your apps, by product name only. Your versions are compared on this Mac and nothing else is sent.

            It takes about \(minutes) minutes, because the database limits how often it can be asked.
            """
    }

    func requestSecurityCheck() {
        if UserDefaults.standard.bool(forKey: Preference.securityConsent) {
            startSecurityCheck()
        } else {
            isAskingConsent = true
        }
    }

    func startSecurityCheck() {
        UserDefaults.standard.set(true, forKey: Preference.securityConsent)
        let targets = checkable
        securityTotal = targets.count
        securityProgress = 0
        securityFailed = []
        log(.security, "Check started. Product names sent to nvd.nist.gov for \(targets.map(\.name).joined(separator: ", "))")
        securityTask = Task {
            let report = await SecurityScanner().scan(targets) { partial in
                await self.record(partial, for: targets)
            }
            record(report, for: targets)
            securityProgress = nil
            let found = targets.filter { report.advisories[$0.url] != nil }.map(\.name)
            log(.security, "Check \(Task.isCancelled ? "stopped" : "finished"): \(report.checked.count) of \(targets.count) looked up, "
                + "\(report.failed.count) failed, known vulnerabilities in \(found.isEmpty ? "none" : found.joined(separator: ", "))")
            if !report.checked.isEmpty { cache.checkedAt = .now }
            cache.save(keeping: apps)
        }
    }

    func stopSecurityCheck() {
        securityTask?.cancel()
    }

    private func record(_ report: SecurityReport, for targets: [AppInfo]) {
        for app in targets where report.checked.contains(app.url) {
            guard let key = SecurityCache.key(app) else { continue }
            cache.advisories[key] = report.advisories[app.url]
            if report.advisories[app.url] == nil { cache.clear.insert(key) } else { cache.clear.remove(key) }
        }
        securityFailed = report.failed
        securityProgress = report.checked.count + report.failed.count
    }
}

extension Severity {
    var label: String {
        switch self {
        case .critical: "Critical"
        case .high: "High"
        case .medium: "Medium"
        case .low: "Low"
        case .unknown: "Unrated"
        }
    }

    /// The same warm scale as idle time: the worse it is, the hotter it reads.
    var color: Color {
        switch self {
        case .critical: Color(hex: 0xD62F52)
        case .high: Color(hex: 0xCF4326)
        case .medium: Color(hex: 0xB06A14)
        case .low: Color(hex: 0x5E4C8C)
        case .unknown: Color(hex: 0x6C6478)
        }
    }
}
