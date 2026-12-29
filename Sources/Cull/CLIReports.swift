import CullCore
import Foundation

/// Only these fields cross the CLI boundary. Never encode an AppInfo, receipt, error from
/// macOS or signing-history dictionary directly. Each can contain unrelated local paths.
struct AppReport: Encodable {
    let name: String
    let bundleID: String?
    let version: String?
    let path: String?
    let sizeBytes: Int64?
    let usage: UsageReport?
    let eligibility: Eligibility
    var security: SignatureReport?

    enum Eligibility: String, Encodable {
        case eligible, kept, running, outsideApplications, unlisted
    }
}

struct UsageReport: Encodable {
    let basis: String
    let daysAgo: Int?

    init(_ app: AppInfo, now: Date) {
        switch app.usage {
        case .running: basis = "running"
        case .opened: basis = app.recentUse == nil ? "openRecord" : "openRecordOrScreenTime"
        case .activity: basis = "fileActivity"
        case .never: basis = app.installed == nil ? "unknown" : "installationEstimate"
        }
        daysAgo = basis == "unknown" ? nil : app.idleDays(now: now)
    }
}

struct ListReport: Encodable {
    struct Group: Encodable {
        let name: String
        let sizeBytes: Int64
        let usage: UsageReport
        let copies: [AppReport]
    }

    let screenTime: String
    let matchedCount: Int
    let apps: [Group]
    let incomplete: Bool?
    let historyAvailable: Bool?
    let checkedCount: Int?
}

struct SignatureReport: Encodable {
    let signature: String
    let notarization: String
    let signer: SigningIdentity?
    let previousSigner: SigningIdentity?
    let comparison: String
    let needsReview: Bool

    init(_ check: TrustCheck, historyAvailable: Bool) {
        signature = check.signature.rawValue
        notarization = switch check.signature {
        case .apple, .appStore: "notRequired"
        case .developerID: check.notarized ? "confirmed" : "unconfirmedOffline"
        default: "notVerified"
        }
        signer = check.verifiedSigner
        previousSigner = historyAvailable ? check.previous : nil
        if !historyAvailable { comparison = "historyUnavailable" }
        else if signer == nil { comparison = "unverified" }
        else if previousSigner == nil { comparison = "noHistory" }
        else { comparison = check.changed ? "changed" : "unchanged" }
        needsReview = check.needsReview
    }
}

struct SecurityReport: Encodable {
    struct Record: Encodable {
        let app: AppReport
        let security: SignatureReport
    }

    let checkedCount: Int
    let unavailableCount: Int
    let historyAvailable: Bool
    let incomplete: Bool
    let matchedCount: Int
    let apps: [Record]
}

struct InspectionReport: Encodable {
    let app: AppReport
    let screenTime: String
    let hasOtherCopies: Bool
    let cacheBytes: Int64?
    let otherBytes: Int64?
    let totalBytes: Int64
    let security: SignatureReport
}

struct PlanReport: Encodable {
    struct File: Encodable {
        let category: String
        let system: Bool
        let sizeBytes: Int64
        let path: String?
    }

    let app: AppReport
    let hasOtherCopies: Bool
    let files: [File]
    let totalBytes: Int64
    let needsPassword: Bool
}
