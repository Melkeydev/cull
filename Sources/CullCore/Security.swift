import Darwin
import Foundation
import Security

/// Share only the compiled rule. Each check still gets a fresh code object and a
/// private requirement, including for two installations with the same identifier.
private struct SigningRule {
    static let apple = Self("anchor apple")
    static let generic = Self("anchor apple generic")
    static let store = Self("certificate leaf[field.1.2.840.113635.100.6.1.9] exists")
    static let developer = Self("certificate leaf[field.1.2.840.113635.100.6.1.13] exists")
    static let notarized = Self("notarized")
    static let development = Self("certificate leaf[field.1.2.840.113635.100.6.1.2] exists or certificate leaf[field.1.2.840.113635.100.6.1.12] exists")

    private let compiled: Data?

    private init(_ expression: String) {
        var requirement: SecRequirement?
        var data: CFData?
        if SecRequirementCreateWithString(expression as CFString, [], &requirement) == errSecSuccess,
           let requirement, SecRequirementCopyData(requirement, [], &data) == errSecSuccess {
            compiled = data as Data?
        } else {
            compiled = nil
        }
    }

    func matches(_ code: SecStaticCode) -> Bool {
        var requirement: SecRequirement?
        guard let compiled, SecRequirementCreateWithData(compiled as CFData, [], &requirement) == errSecSuccess,
              let requirement else { return false }
        return SecStaticCodeCheckValidity(code, .noNetworkAccess, requirement) == errSecSuccess
    }
}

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
    public enum Signature: String, Sendable {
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

    /// Only identities that passed both the seal and Apple certificate checks can be remembered.
    public var verifiedSigner: SigningIdentity? {
        guard error == nil, let signer, !signer.team.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        switch signature {
        case .apple, .appStore, .developerID, .development: return signer
        default: return nil
        }
    }

    public var changed: Bool {
        guard let previous, let signer = verifiedSigner else { return false }
        return previous.team != signer.team
    }

    public var becameUnsigned: Bool { previous != nil && signature == .unsigned }

    /// Show changed signers and broken signatures before less urgent checks, even inside a group.
    public var reviewPriority: Int {
        if changed || becameUnsigned || signature == .invalid { return 2 }
        switch signature {
        case .apple, .appStore, .developerID: return 0
        default: return 1
        }
    }

    public var needsReview: Bool { reviewPriority > 0 }

    public var label: String {
        if changed { return "Signer changed" }
        if becameUnsigned { return "Now unsigned" }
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
        if SigningRule.apple.matches(code) {
            return Self(.apple, signer: SigningIdentity(team: "Apple", name: "Apple"), previous: previous)
        }
        guard SigningRule.generic.matches(code),
              let team = info[kSecCodeInfoTeamIdentifier as String] as? String, !team.isEmpty else {
            return Self(.unverified, previous: previous)
        }
        if SigningRule.store.matches(code) {
            return Self(.appStore, signer: SigningIdentity(team: team, name: "Mac App Store"), previous: previous)
        }
        let certs = info[kSecCodeInfoCertificates as String] as? [SecCertificate]
        let subject = certs?.first.flatMap { SecCertificateCopySubjectSummary($0) as String? }
        let signer = SigningIdentity.developer(team: team, subject: subject)
        if SigningRule.developer.matches(code) {
            // Only a positive local result confirms notarization. An absent ticket is inconclusive.
            return Self(.developerID, signer: signer, previous: previous, notarized: SigningRule.notarized.matches(code))
        }
        if SigningRule.development.matches(code) {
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

/// Remember the first verified team at each path until someone confirms a change.
public struct SigningHistory: Codable, Sendable {
    public enum Conflict: Error { case app, history }

    private var signers: [String: SigningIdentity] = [:]
    // A scan can take minutes. Detect another copy of Cull saving a newer decision meanwhile.
    private var saved: [String: SigningIdentity] = [:]
    private enum CodingKeys: CodingKey { case signers }
    public static let file = CullBuild.current.support.appending(path: "signers.json")

    public init() {}

    public subscript(_ url: URL) -> SigningIdentity? { signers[url.standardizedFileURL.path] }

    public mutating func record(_ results: [URL: TrustCheck]) {
        for (url, check) in results {
            // Renewing a certificate may change the name without changing the team.
            guard url.isFileURL, let signer = check.verifiedSigner,
                  check.previous == self[url], !check.changed else { continue }
            signers[url.standardizedFileURL.path] = signer
        }
    }

    /// The user saw one specific copy and signer. Verify both again before saving their choice.
    public static func remember(_ shown: TrustCheck, for app: URL) async throws -> TrustCheck {
        try await remember(shown, for: app, in: file, inspect: TrustCheck.inspect)
    }

    static func remember(
        _ shown: TrustCheck, for app: URL, in file: URL,
        inspect: @escaping @Sendable (URL, SigningIdentity?) -> TrustCheck
    ) async throws -> TrustCheck {
        try Task.checkCancellation()
        guard app.isFileURL, shown.changed, let signer = shown.verifiedSigner else { throw Conflict.app }
        let current = await Task.detached(priority: .utility) { inspect(app, shown.previous) }.value
        try Task.checkCancellation()
        guard current.verifiedSigner == signer, current.signature == shown.signature,
              current.previous == shown.previous else { throw Conflict.app }
        var history = try load(from: file)
        guard history[app] == shown.previous else { throw Conflict.history }
        history.signers[app.standardizedFileURL.path] = signer
        try history.save(to: file)
        return TrustCheck(current.signature, signer: signer, previous: signer, notarized: current.notarized)
    }

    public static func load(from url: URL = file) throws -> Self {
        var entry = stat()
        guard lstat(url.path, &entry) == 0 else {
            if errno == ENOENT { return Self() }
            throw CocoaError(.fileReadUnknown)
        }
        guard entry.st_mode & S_IFMT == S_IFREG else { throw CocoaError(.fileReadCorruptFile) }
        var history = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        guard history.signers.allSatisfy({ path, signer in
            path.hasPrefix("/") && !signer.team.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) else { throw CocoaError(.fileReadCorruptFile) }
        history.saved = history.signers
        return history
    }

    public mutating func save(to url: URL = file) throws {
        guard signers != saved else { return }
        try Task.checkCancellation()
        let folder = url.deletingLastPathComponent()
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Coordinate writers on the directory because replacing the JSON also replaces its inode.
        let lock = open(folder.path, O_RDONLY | O_DIRECTORY | O_EXLOCK | O_NONBLOCK | O_CLOEXEC)
        guard lock >= 0 else {
            if errno == EWOULDBLOCK { throw Conflict.history }
            throw CocoaError(.fileWriteUnknown)
        }
        defer { close(lock) }

        // Keep the record private even while writing. Only replace it after every check succeeds.
        let temporary = folder.appending(path: UUID().uuidString)
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { unlink(temporary.path) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try handle.write(contentsOf: JSONEncoder().encode(self))
        try handle.close()
        guard try Self.load(from: url).signers == saved else { throw Conflict.history }
        try Task.checkCancellation()
        guard rename(temporary.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        saved = signers
    }
}

/// Bound disk work, report small apps first and stop scheduling work on cancellation.
public enum TrustScanner {
    private actor Results {
        var values: [URL: TrustCheck] = [:]
        func record(_ batch: [URL: TrustCheck]) { values.merge(batch) { _, latest in latest } }
    }

    package static func collect(
        _ apps: [AppInfo], history: SigningHistory, serial: Bool = false,
        inspect: @escaping @Sendable (URL, SigningIdentity?) -> TrustCheck = TrustCheck.inspect
    ) async -> [URL: TrustCheck] {
        let results = Results()
        await scanBatches(apps, history: history, inspect: inspect, serial: serial) { batch in
            await results.record(batch)
        }
        return await results.values
    }

    public static func scan(
        _ apps: [AppInfo], history: SigningHistory,
        inspect: @escaping @Sendable (URL, SigningIdentity?) -> TrustCheck = TrustCheck.inspect,
        progress: @Sendable (URL, TrustCheck) async -> Void
    ) async {
        await scanBatches(apps, history: history, inspect: inspect, batchSize: 1) { batch in
            for (url, result) in batch { await progress(url, result) }
        }
    }

    /// Show the first result promptly. Let the window redraw once for a burst of small apps.
    package static func scanBatches(
        _ apps: [AppInfo], history: SigningHistory,
        inspect: @escaping @Sendable (URL, SigningIdentity?) -> TrustCheck = TrustCheck.inspect,
        batchSize: Int = 12,
        serial: Bool = false,
        progress: @Sendable ([URL: TrustCheck]) async -> Void
    ) async {
        await withTaskGroup(of: (URL, TrustCheck).self) { group in
            var pending = apps.sorted {
                if $0.hasSize != $1.hasSize { return $0.hasSize }
                return $0.size < $1.size
            }.makeIterator()
            var batch: [URL: TrustCheck] = [:]
            var nextUpdate = ContinuousClock.now
            var remaining = apps.count
            func schedule(_ url: URL) {
                group.addTask(priority: serial ? .background : .utility) {
                    (url, autoreleasepool { inspect(url, history[url]) })
                }
            }
            for _ in 0..<(serial ? 1 : 2) {
                if let app = pending.next(), !Task.isCancelled { schedule(app.url) }
            }
            for await (url, result) in group {
                guard !Task.isCancelled else { break }
                batch[url] = result
                remaining -= 1
                if batch.count >= batchSize || remaining <= 1 || .now >= nextUpdate {
                    await progress(batch)
                    batch.removeAll(keepingCapacity: true)
                    nextUpdate = .now + .milliseconds(100)
                }
                if let app = pending.next(), !Task.isCancelled { schedule(app.url) }
            }
        }
    }
}
