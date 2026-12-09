import Foundation
import Testing
@testable import CullCore

@Suite struct SecurityTests {
    let product = Product("acme", "widget")

    /// One API page with `matches` as the vulnerable entries of a CVE each, plus optional host systems.
    func page(_ cves: [(id: String, severity: String, matches: [[String: Any]], systems: [String])]) throws -> Data {
        let vulnerabilities = cves.map { cve -> [String: Any] in
            let vulnerable = cve.matches.map { $0.merging(["vulnerable": true]) { a, _ in a } }
            let systems = cve.systems.map { ["vulnerable": false, "criteria": $0] as [String: Any] }
            return ["cve": [
                "id": cve.id,
                "descriptions": [["lang": "es", "value": "no"], ["lang": "en", "value": "Summary of \(cve.id)"]],
                "metrics": ["cvssMetricV31": [["cvssData": ["baseSeverity": cve.severity]]]],
                "configurations": [["nodes": [["cpeMatch": vulnerable], ["cpeMatch": systems]]]],
            ]]
        }
        return try JSONSerialization.data(withJSONObject: ["totalResults": 1234, "vulnerabilities": vulnerabilities])
    }

    func cpe(_ product: String = "widget", version: String = "*", update: String = "*", target: String = "*") -> String {
        "cpe:2.3:a:acme:\(product):\(version):\(update):*:*:*:\(target):*:*"
    }

    @Test func matchesOnlyTheInstalledVersionOnMac() throws {
        let data = try page([
            ("CVE-1", "HIGH", [["criteria": cpe(), "versionStartIncluding": "3.5.0", "versionEndExcluding": "3.5.11"]], []),
            ("CVE-2", "CRITICAL", [["criteria": cpe(), "versionEndExcluding": "3.5.2"]], []),            // already fixed
            ("CVE-3", "MEDIUM", [["criteria": cpe(), "versionEndIncluding": "3.6.9"]], []),              // no fix named
            ("CVE-4", "HIGH", [["criteria": cpe(version: "3.5.5", update: "beta1")]], []),               // a beta, not the release
            ("CVE-5", "LOW", [["criteria": cpe(version: "3.5.5")]], []),                                  // exactly this release
            ("CVE-6", "CRITICAL", [["criteria": cpe(target: "android"), "versionEndExcluding": "9.0"]], []),
            ("CVE-7", "CRITICAL", [["criteria": cpe(), "versionEndExcluding": "9.0"]], ["cpe:2.3:o:microsoft:windows:-:*:*:*:*:*:*:*"]),
            ("CVE-8", "HIGH", [["criteria": cpe(), "versionEndExcluding": "4.0"]], ["cpe:2.3:o:microsoft:windows:-:*:*:*:*:*:*:*", "cpe:2.3:o:apple:macos:-:*:*:*:*:*:*:*"]),
            ("CVE-9", "CRITICAL", [["criteria": cpe("widget_pro"), "versionEndExcluding": "9.0"]], []),  // another product
            ("CVE-10", "HIGH", [["criteria": cpe(), "versionEndExcluding": "not-a-version"]], []),        // unreadable bound
        ])
        let result = try NVD.matches(in: data, product: product, version: "3.5.5 (4821)")
        #expect(result.total == 1234)
        #expect(result.found.map(\.id) == ["CVE-1", "CVE-3", "CVE-5", "CVE-8"])
        #expect(result.found.map(\.severity) == [.high, .medium, .low, .high])
        #expect(result.found.map(\.fixedIn) == ["3.5.11", nil, nil, "4.0"])
        #expect(result.found.first?.summary == "Summary of CVE-1")
    }

    @Test func aVersionWithNoNumbersMatchesNothing() throws {
        let data = try page([("CVE-1", "HIGH", [["criteria": cpe()]], [])])
        #expect(try NVD.matches(in: data, product: product, version: "").found.isEmpty)
        #expect(try NVD.matches(in: data, product: product, version: "1.0").found.count == 1)
    }

    @Test func versionsCompareByNumberNotByText() {
        #expect(Version.parse("7.1.9 (88375)") == [7, 1, 9])
        #expect(Version.parse("Version 2.0") == [2, 0])
        #expect(Version.parse("beta") == nil)
        #expect(Version.compare([3, 10], [3, 9]) == .orderedDescending)
        #expect(Version.compare([3, 5], [3, 5, 0]) == .orderedSame)
        #expect(Version.compare([157, 0, 8103, 39], [157, 0, 8103, 100]) == .orderedAscending)
    }

    @Test func advisoryNamesAFixOnlyWhenEveryVulnerabilityHasOne() {
        func vulnerability(_ id: String, _ severity: Severity, fix: String?) -> Vulnerability {
            Vulnerability(id: id, severity: severity, summary: "", fixedIn: fix)
        }
        let fixable = Advisory(vulnerabilities: [vulnerability("a", .high, fix: "3.9"), vulnerability("b", .low, fix: "3.10.1")])
        #expect(fixable.fixedIn == "3.10.1")
        #expect(fixable.worst == .high)
        #expect(Advisory(vulnerabilities: [vulnerability("a", .high, fix: "3.9"), vulnerability("b", .low, fix: nil)]).fixedIn == nil)
    }

    @Test func scannerAsksForProductsOnlyAndPagesToTheNewestEntries() async throws {
        let app = AppInfo(url: URL(filePath: "/Applications/iTerm.app"), name: "iTerm", bundleID: "com.googlecode.iterm2", version: "3.5.5")
        let unknown = AppInfo(url: URL(filePath: "/Applications/Mystery.app"), name: "Mystery", bundleID: "com.example.mystery", version: "1.0")
        let unversioned = AppInfo(url: URL(filePath: "/Applications/Old.app"), name: "Old", bundleID: "com.googlecode.iterm2")
        let iterm = Product("iterm2", "iterm2")
        let response = try page([("CVE-1", "HIGH", [["criteria": "cpe:2.3:a:iterm2:iterm2:*:*:*:*:*:*:*:*", "versionEndIncluding": "3.6.9"]], [])])

        let requests = Requests()
        var scanner = SecurityScanner()
        scanner.pause = .zero
        scanner.fetch = { url in
            await requests.record(url)
            return response
        }
        let report = await scanner.scan([app, unknown, unversioned])

        #expect(report.checked == [app.url])
        #expect(report.advisories[app.url]?.vulnerabilities.map(\.id) == ["CVE-1"])
        let asked = await requests.urls
        #expect(asked == [NVD.endpoint(for: iterm), NVD.endpoint(for: iterm, startIndex: 1234 - NVD.pageSize)])
        #expect(asked.allSatisfy { !$0.absoluteString.contains("3.5.5") })
    }

    @Test func readsFurtherBackWhileNewPagesAreFullOfHits() async throws {
        let app = AppInfo(url: URL(filePath: "/Applications/iTerm.app"), name: "iTerm", bundleID: "com.googlecode.iterm2", version: "3.5.5")
        let match = ["criteria": "cpe:2.3:a:iterm2:iterm2:*:*:*:*:*:*:*:*", "versionEndExcluding": "4.0"]
        let requests = Requests()
        var scanner = SecurityScanner()
        scanner.pause = .zero
        scanner.fetch = { url in
            let start = await requests.record(url)
            // Every page but the oldest one read is dense with hits; ids differ per page.
            return try page((0..<(start == 634 ? 3 : 60)).map { ("CVE-\(start)-\($0)", "HIGH", [match], []) })
        }
        let report = await scanner.scan([app])
        #expect(await requests.starts == [0, 1034, 834, 634])
        #expect(report.advisories[app.url]?.vulnerabilities.count == 60 * 3 + 3)
    }

    @Test func aFailedLookupIsReportedNotSwallowed() async {
        let app = AppInfo(url: URL(filePath: "/Applications/iTerm.app"), name: "iTerm", bundleID: "com.googlecode.iterm2", version: "3.5.5")
        var scanner = SecurityScanner()
        scanner.pause = .zero
        scanner.fetch = { _ in throw URLError(.notConnectedToInternet) }
        let report = await scanner.scan([app])
        #expect(report.failed == [app.url])
        #expect(report.checked.isEmpty)
    }
}

private actor Requests {
    var urls: [URL] = []
    var starts: [Int] { urls.map { Int(URLComponents(url: $0, resolvingAgainstBaseURL: false)!.queryItems!.last!.value!)! } }

    @discardableResult
    func record(_ url: URL) -> Int {
        urls.append(url)
        return starts.last!
    }
}
