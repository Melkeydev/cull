import Foundation
import Security

/// A verified Apple signing team. Certificate renewals can change the name but keep the same team.
public struct SigningIdentity: Codable, Sendable, Equatable {
    public let team: String
    public let name: String

    public init(team: String, name: String) {
        self.team = team
        self.name = name
    }

    /// The sheet already shows the certificate type and team in separate fields.
    static func developer(team: String, subject: String?) -> Self {
        var name = subject ?? ""
        for prefix in ["Developer ID Application: ", "Apple Development: ", "Mac Developer: "] where name.hasPrefix(prefix) {
            name.removeFirst(prefix.count)
            break
        }
        let suffix = " (\(team))"
        if name.hasSuffix(suffix) { name.removeLast(suffix.count) }
        return Self(team: team, name: name.isEmpty ? "Team \(team)" : name)
    }
}

/// A point-in-time check of one specific bundle. No result is a verdict on the app's behaviour.
public struct TrustCheck: Sendable, Equatable {
    public enum Signature: Sendable {
        case apple, appStore, developerID, development, adHoc, unsigned, unverified, invalid, unavailable
    }

    public let signature: Signature
    public let signer: SigningIdentity?
    public let previous: SigningIdentity?
    public let notarized: Bool
    public let error: String?

    public init(_ signature: Signature, signer: SigningIdentity? = nil, previous: SigningIdentity? = nil,
                notarized: Bool = false, error: String? = nil) {
        self.signature = signature
        self.signer = signer
        self.previous = previous
        self.notarized = notarized
        self.error = error
    }

    public var changed: Bool {
        guard let previous, let signer else { return false }
        return previous.team != signer.team
    }

    /// Show changed signers and broken signatures before less urgent checks, even inside a group.
    public var reviewPriority: Int {
        if changed || signature == .invalid { return 2 }
        switch signature {
        case .apple, .appStore, .developerID: return 0
        default: return 1
        }
    }

    public var needsReview: Bool { reviewPriority > 0 }

    public var label: String {
        if changed { return "Signer changed" }
        switch signature {
        case .apple: return "Apple"
        case .appStore: return "App Store"
        case .developerID: return notarized ? "Notarized" : "Signed"
        case .development: return "Development"
        case .adHoc: return "Ad hoc"
        case .unsigned: return "Unsigned"
        case .unverified: return "Unknown signer"
        case .invalid: return "Invalid signature"
        case .unavailable: return "Check failed"
        }
    }

    public var notarizationText: String {
        switch signature {
        case .apple, .appStore: return "Not required"
        case .developerID: return notarized ? "Confirmed by macOS" : "Unconfirmed offline"
        default: return "Not verified"
        }
    }

    public static func inspect(_ url: URL, previous: SigningIdentity? = nil) -> Self {
        var code: SecStaticCode?
        let created = SecStaticCodeCreateWithPath(url as CFURL, [], &code)
        guard created == errSecSuccess, let code else { return failure(created, previous: previous) }

        // Validate the seal, including resources and nested code, before reading any identity.
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        let validity = SecStaticCodeCheckValidity(code, flags.union(.noNetworkAccess), nil)
        guard validity == errSecSuccess else { return failure(validity, previous: previous) }

        var dictionary: CFDictionary?
        let result = SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &dictionary)
        guard result == errSecSuccess, let info = dictionary as? [String: Any],
              let bits = info[kSecCodeInfoFlags as String] as? UInt32 else {
            return Self(.unavailable, previous: previous)
        }
        if SecCodeSignatureFlags(rawValue: bits).contains(.adhoc) {
            return Self(.adHoc, previous: previous)
        }

        // Test the certificate chain with macOS requirements. A display name alone proves nothing.
        func matches(_ expression: String) -> Bool {
            var requirement: SecRequirement?
            guard SecRequirementCreateWithString(expression as CFString, [], &requirement) == errSecSuccess,
                  let requirement else { return false }
            return SecStaticCodeCheckValidity(code, .noNetworkAccess, requirement) == errSecSuccess
        }

        if matches("anchor apple") {
            return Self(.apple, signer: SigningIdentity(team: "Apple", name: "Apple"), previous: previous)
        }
        guard matches("anchor apple generic"),
              let team = info[kSecCodeInfoTeamIdentifier as String] as? String, !team.isEmpty else {
            return Self(.unverified, previous: previous)
        }
        if matches("certificate leaf[field.1.2.840.113635.100.6.1.9] exists") {
            return Self(.appStore, signer: SigningIdentity(team: team, name: "Mac App Store"), previous: previous)
        }
        let certs = info[kSecCodeInfoCertificates as String] as? [SecCertificate]
        let subject = certs?.first.flatMap { SecCertificateCopySubjectSummary($0) as String? }
        let signer = SigningIdentity.developer(team: team, subject: subject)
        if matches("certificate leaf[field.1.2.840.113635.100.6.1.13] exists") {
            // Only a positive local result confirms notarization. An absent ticket is inconclusive.
            return Self(.developerID, signer: signer, previous: previous, notarized: matches("notarized"))
        }
        if matches("certificate leaf[field.1.2.840.113635.100.6.1.2] exists or certificate leaf[field.1.2.840.113635.100.6.1.12] exists") {
            return Self(.development, signer: signer, previous: previous)
        }
        return Self(.unverified, previous: previous)
    }

    static func failure(_ status: OSStatus, previous: SigningIdentity?) -> Self {
        let signature: Signature
        switch status {
        case errSecCSUnsigned: signature = .unsigned
        case errSecCSSignatureUntrusted: signature = .unverified
        case errSecCSSignatureFailed, errSecCSSignatureInvalid, errSecCSResourcesInvalid,
             errSecCSBadResource, errSecCSInfoPlistFailed, errSecCSResourcesNotFound,
             errSecCSBadNestedCode, errSecCSUnsignedNestedCode, errSecCSResourceDirectoryFailed,
             errSecCSBadMainExecutable, errSecCSInvalidTeamIdentifier, errSecCSBadTeamIdentifier,
             errSecCSResourcesNotSealed, errSecCSRevokedNotarization, errSecCertificateRevoked:
            signature = .invalid
        default: signature = .unavailable
        }
        return Self(signature, previous: previous, error: SecCopyErrorMessageString(status, nil) as String?)
    }
}

/// Retain only the last verified identity for each path. Different copies can have different signers.
public struct SigningHistory: Codable, Sendable {
    private var signers: [String: SigningIdentity] = [:]
    public static let file = URL.applicationSupportDirectory.appending(path: "Cull/signers.json")

    public init() {}

    public subscript(_ url: URL) -> SigningIdentity? { signers[url.standardizedFileURL.path] }

    public mutating func record(_ results: [URL: TrustCheck]) {
        for (url, check) in results {
            if let signer = check.signer { signers[url.standardizedFileURL.path] = signer }
        }
    }

    public static func load(from url: URL = file) throws -> Self {
        guard FileManager.default.fileExists(atPath: url.path) else { return Self() }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }

    public func save(to url: URL = file) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

/// Bound disk work, report small apps first and stop scheduling work on cancellation.
public enum TrustScanner {
    public static func scan(
        _ apps: [AppInfo], history: SigningHistory,
        inspect: @escaping @Sendable (URL, SigningIdentity?) -> TrustCheck = TrustCheck.inspect,
        progress: @Sendable (URL, TrustCheck) async -> Void
    ) async {
        await withTaskGroup(of: (URL, TrustCheck).self) { group in
            var pending = apps.sorted { $0.size < $1.size }.makeIterator()
            func schedule(_ url: URL) {
                group.addTask(priority: .utility) {
                    (url, autoreleasepool { inspect(url, history[url]) })
                }
            }
            for _ in 0..<2 {
                if let app = pending.next(), !Task.isCancelled { schedule(app.url) }
            }
            for await (url, result) in group {
                guard !Task.isCancelled else { break }
                await progress(url, result)
                if let app = pending.next(), !Task.isCancelled { schedule(app.url) }
            }
        }
    }
}
