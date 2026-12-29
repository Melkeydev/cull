import CryptoKit
import Foundation

/// The notification contains counts only. Names, paths and teams stay off the lock screen.
package struct SigningNotice: Equatable, Sendable {
    package var changed = 0
    package var unsigned = 0

    package var title: String {
        if unsigned == 0 { return changed == 1 ? "An app changed signing teams" : "\(changed) apps changed signing teams" }
        if changed == 0 { return unsigned == 1 ? "An app is now unsigned" : "\(unsigned) apps are now unsigned" }
        return "\(changed + unsigned) apps have signing changes"
    }

    package var body: String { "Open Security in \(CullBuild.current.name) to review the changes." }
}

/// Compare with the same verified history as the window. A notification never accepts
/// the new team. Only Remember new team in the window can do that.
package enum SigningAlerts {
    /// Retain a fingerprint of the last delivered change at each location. Inconclusive
    /// checks don't count as a return to the original signer.
    static func changes(_ checks: [URL: TrustCheck], notified: [String: String])
        -> (notice: SigningNotice?, next: [String: String]) {
        func key(_ fields: String...) -> String {
            Data(SHA256.hash(data: Data(fields.joined(separator: "\0").utf8))).base64EncodedString()
        }
        var notice = SigningNotice()
        var next: [String: String] = [:]
        for (url, result) in checks {
            guard let previous = result.previous else { continue }
            let path = key(url.standardizedFileURL.path)
            guard result.changed || result.becameUnsigned else {
                if result.verifiedSigner == nil { next[path] = notified[path] }
                continue
            }
            let change = key(previous.team, result.verifiedSigner?.team ?? "")
            next[path] = change
            guard notified[path] != change else { continue }
            if result.changed { notice.changed += 1 }
            else { notice.unsigned += 1 }
        }
        return (notice.changed + notice.unsigned > 0 ? notice : nil, next)
    }

    /// A failed delivery must be retried on the next run. The caller saves the returned
    /// fingerprints only after the notification center has accepted the request.
    package static func run(
        apps: [AppInfo], historyFile: URL = SigningHistory.file, notified: [String: String],
        enabled: @Sendable () -> Bool,
        inspect: @escaping @Sendable (URL, SigningIdentity?) -> TrustCheck = TrustCheck.inspect,
        deliver: @Sendable (SigningNotice) async throws -> Void
    ) async throws -> [String: String] {
        try Task.checkCancellation()
        guard enabled() else { return notified }
        let history = try SigningHistory.load(from: historyFile)
        let checks = await TrustScanner.collect(apps, history: history, serial: true, inspect: inspect)
        try Task.checkCancellation()
        guard enabled(), checks.count == apps.count else { return notified }

        // A confirmation in the window during this scan takes precedence.
        var latest = try SigningHistory.load(from: historyFile)
        guard checks.allSatisfy({ latest[$0.key] == $0.value.previous }) else { throw SigningHistory.Conflict.history }
        latest.record(checks)
        try latest.save(to: historyFile)
        let (notice, next) = changes(checks, notified: notified)
        try Task.checkCancellation()
        guard enabled() else { return notified }
        if let notice { try await deliver(notice) }
        return next
    }
}
