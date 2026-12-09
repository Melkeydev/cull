import Foundation

/// How an app is named in the National Vulnerability Database: its CPE vendor and product.
public struct Product: Hashable, Sendable {
    public let vendor: String
    public let product: String
    /// Brave reports Chromium's major version in front of its own; the database knows only its own.
    let dropsFirstVersionComponent: Bool

    public init(_ vendor: String, _ product: String, dropsFirstVersionComponent: Bool = false) {
        self.vendor = vendor
        self.product = product
        self.dropsFirstVersionComponent = dropsFirstVersionComponent
    }
}

public enum Severity: Int, Sendable, Comparable, Codable, CaseIterable {
    case unknown, low, medium, high, critical

    init(_ text: String?) {
        switch text?.uppercased() {
        case "LOW": self = .low
        case "MEDIUM": self = .medium
        case "HIGH": self = .high
        case "CRITICAL": self = .critical
        default: self = .unknown
        }
    }

    public static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
}

public struct Vulnerability: Identifiable, Sendable, Hashable, Codable {
    /// The CVE identifier.
    public let id: String
    public let severity: Severity
    public let summary: String
    /// The first version without it, when the database names one.
    public let fixedIn: String?

    public init(id: String, severity: Severity, summary: String, fixedIn: String?) {
        self.id = id
        self.severity = severity
        self.summary = summary
        self.fixedIn = fixedIn
    }
}

/// What is known against one installed app at its installed version.
public struct Advisory: Sendable, Hashable, Codable {
    /// Worst first.
    public let vulnerabilities: [Vulnerability]

    public init(vulnerabilities: [Vulnerability]) {
        self.vulnerabilities = vulnerabilities
    }

    public var worst: Severity { vulnerabilities.map(\.severity).max() ?? .unknown }

    /// The version that clears every listed vulnerability, when the database names a fix for all of them.
    public var fixedIn: String? {
        let fixes = vulnerabilities.map(\.fixedIn)
        guard !fixes.isEmpty, !fixes.contains(nil) else { return nil }
        return fixes.compactMap { $0 }.max { Version.compare(Version.parse($0) ?? [], Version.parse($1) ?? []) == .orderedAscending }
    }
}

public enum Version {
    /// The first dotted run of numbers: "7.1.9 (88375)" and "Version 7.1.9" both give [7, 1, 9].
    public static func parse(_ text: String) -> [Int]? {
        guard let start = text.firstIndex(where: \.isNumber) else { return nil }
        let run = text[start...].prefix { $0.isNumber || $0 == "." }
        let parts = run.split(separator: ".").map { Int($0) }
        return parts.isEmpty || parts.contains(nil) ? nil : parts.compactMap { $0 }
    }

    /// Missing trailing components count as zero, so 3.5 equals 3.5.0.
    public static func compare(_ a: [Int], _ b: [Int]) -> ComparisonResult {
        for index in 0..<max(a.count, b.count) {
            let (x, y) = (index < a.count ? a[index] : 0, index < b.count ? b[index] : 0)
            if x != y { return x < y ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }
}

/// Reads the National Vulnerability Database's CVE API (https://nvd.nist.gov/developers/vulnerabilities).
public enum NVD {
    public static let pageSize = 200

    /// Asks for one product's CVEs. Only the product name is sent; the installed version is
    /// compared on this Mac.
    public static func endpoint(for product: Product, startIndex: Int = 0) -> URL {
        var components = URLComponents(string: "https://services.nvd.nist.gov/rest/json/cves/2.0")!
        components.queryItems = [
            .init(name: "virtualMatchString", value: "cpe:2.3:a:\(product.vendor):\(product.product)"),
            .init(name: "resultsPerPage", value: String(pageSize)),
            .init(name: "startIndex", value: String(startIndex)),
        ]
        return components.url!
    }

    /// The CVEs in one API response that affect `version` of `product` running on macOS, and how
    /// many CVEs the database holds for the product in all.
    public static func matches(in response: Data, product: Product, version: String) throws -> (found: [Vulnerability], total: Int) {
        let page = try JSONDecoder().decode(Page.self, from: response)
        guard var installed = Version.parse(version) else { return ([], page.totalResults) }
        if product.dropsFirstVersionComponent { installed.removeFirst() }

        let found = page.vulnerabilities.compactMap { entry -> Vulnerability? in
            let hits = (entry.cve.configurations ?? []).flatMap { $0.hits(product: product, installed: installed) }
            guard !hits.isEmpty else { return nil }
            let fixes = hits.map(\.versionEndExcluding)
            return Vulnerability(
                id: entry.cve.id,
                severity: entry.cve.severity,
                summary: entry.cve.descriptions?.first { $0.lang == "en" }?.value ?? "",
                fixedIn: fixes.contains(nil) ? nil : fixes.compactMap { $0 }.max {
                    Version.compare(Version.parse($0) ?? [], Version.parse($1) ?? []) == .orderedAscending
                })
        }
        return (found, page.totalResults)
    }

    struct Page: Decodable {
        let totalResults: Int
        let vulnerabilities: [Entry]
    }

    struct Entry: Decodable {
        let cve: CVE
    }

    struct CVE: Decodable {
        struct Description: Decodable {
            let lang: String
            let value: String
        }

        struct Metric: Decodable {
            struct Data: Decodable { let baseSeverity: String? }
            let cvssData: Data?
            let baseSeverity: String?
        }

        let id: String
        let descriptions: [Description]?
        let metrics: [String: [Metric]]?
        let configurations: [Configuration]?

        /// From the newest scoring scheme the entry carries.
        var severity: Severity {
            for scheme in ["cvssMetricV40", "cvssMetricV31", "cvssMetricV30", "cvssMetricV2"] {
                if let metric = metrics?[scheme]?.first {
                    return Severity(metric.cvssData?.baseSeverity ?? metric.baseSeverity)
                }
            }
            return .unknown
        }
    }

    struct Configuration: Decodable {
        struct Node: Decodable { let cpeMatch: [Match]? }
        let nodes: [Node]

        /// The entries that say this product, at this version, on a Mac, is vulnerable.
        func hits(product: Product, installed: [Int]) -> [Match] {
            let all = nodes.flatMap { $0.cpeMatch ?? [] }
            // A configuration can require a host system ("Chrome on Android"). Skip it unless
            // macOS is one of the systems named.
            let systems = all.filter { !$0.vulnerable && $0.field(2) == "o" }
            guard systems.isEmpty || systems.contains(where: \.isMacOS) else { return [] }
            return all.filter { $0.vulnerable && $0.names(product) && $0.covers(installed) }
        }
    }

    struct Match: Decodable {
        let vulnerable: Bool
        /// cpe:2.3:part:vendor:product:version:update:edition:language:sw_edition:target_sw:target_hw:other
        let criteria: String
        let versionStartIncluding: String?
        let versionStartExcluding: String?
        let versionEndIncluding: String?
        let versionEndExcluding: String?

        func field(_ index: Int) -> String {
            let fields = criteria.split(separator: ":", omittingEmptySubsequences: false)
            return index < fields.count ? String(fields[index]) : "*"
        }

        var isMacOS: Bool {
            field(3) == "apple" && ["macos", "mac_os_x", "mac_os"].contains(field(4))
        }

        func names(_ product: Product) -> Bool {
            field(3) == product.vendor && field(4) == product.product
                && ["*", "-", "macos", "mac_os_x", "mac_os", "mac"].contains(field(10))
        }

        /// A bound that cannot be read as a version never matches: better to miss than to accuse.
        func covers(_ installed: [Int]) -> Bool {
            let bounds: [(String?, [ComparisonResult])] = [
                (versionStartIncluding, [.orderedSame, .orderedDescending]),
                (versionStartExcluding, [.orderedDescending]),
                (versionEndIncluding, [.orderedSame, .orderedAscending]),
                (versionEndExcluding, [.orderedAscending]),
            ]
            let stated = bounds.filter { $0.0 != nil }
            if !stated.isEmpty {
                return stated.allSatisfy { bound, allowed in
                    Version.parse(bound!).map { allowed.contains(Version.compare(installed, $0)) } ?? false
                }
            }
            switch field(5) {
            case "*": return true
            case "-": return false
            default:
                // An exact version, but not one of its betas or release candidates.
                guard ["*", "-"].contains(field(6)), let exact = Version.parse(field(5)) else { return false }
                return Version.compare(installed, exact) == .orderedSame
            }
        }
    }
}

public struct SecurityReport: Sendable {
    /// Apps with at least one known vulnerability, keyed by app URL.
    public var advisories: [URL: Advisory] = [:]
    /// Apps that were looked up, vulnerable or not.
    public var checked: Set<URL> = []
    /// Apps the lookup failed for (network trouble or the database's rate limit).
    public var failed: Set<URL> = []

    public init() {}
}

public struct SecurityScanner: Sendable {
    /// Without an API key the database allows 5 requests in any 30 seconds.
    public var pause: Duration = .seconds(6.5)
    public var fetch: @Sendable (URL) async throws -> Data = { url in
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    /// How many pages back from the newest a single product is worth.
    static let deepestPage = 5

    public init() {}

    /// The apps this scanner knows how to look up: those with a database name and a readable version.
    public static func checkable(_ apps: [AppInfo]) -> [AppInfo] {
        apps.filter { app in
            app.version.flatMap(Version.parse) != nil && !KnownProducts.products(for: app).isEmpty
        }
    }

    /// Looks each app up, one request at a time. `progress` receives the findings so far after
    /// each app. Cancelling the task stops the scan and returns what was found until then.
    public func scan(
        _ apps: [AppInfo], progress: @Sendable (SecurityReport) async -> Void = { _ in }
    ) async -> SecurityReport {
        var report = SecurityReport()
        var isFirstRequest = true
        for app in Self.checkable(apps) {
            guard !Task.isCancelled else { break }
            do {
                var found: [Vulnerability] = []
                for product in KnownProducts.products(for: app) {
                    // The database lists oldest first. For a product with thousands of entries the
                    // first page gives the count, then the scan reads back from the newest for as
                    // long as the pages are still dense with hits on this version.
                    var next: Int? = 0
                    var pagesBack = 0
                    while let start = next {
                        if !isFirstRequest { try await Task.sleep(for: pause) }
                        isFirstRequest = false
                        let data = try await fetch(NVD.endpoint(for: product, startIndex: start))
                        let page = try NVD.matches(in: data, product: product, version: app.version ?? "")
                        found += page.found
                        if start == 0 {
                            next = page.total > NVD.pageSize ? page.total - NVD.pageSize : nil
                        } else {
                            pagesBack += 1
                            let isDense = page.found.count > NVD.pageSize / 4
                            next = isDense && pagesBack < Self.deepestPage && start > NVD.pageSize
                                ? max(NVD.pageSize, start - NVD.pageSize) : nil
                        }
                    }
                }
                report.checked.insert(app.url)
                if !found.isEmpty {
                    let unique = Dictionary(found.map { ($0.id, $0) }) { first, _ in first }.values
                    report.advisories[app.url] = Advisory(vulnerabilities: unique.sorted {
                        ($0.severity, $1.id) > ($1.severity, $0.id)
                    })
                }
            } catch {
                if Task.isCancelled { break }
                report.failed.insert(app.url)
            }
            await progress(report)
        }
        return report
    }
}
