import Foundation

/// macOS separates preferences by bundle ID. Keep files and launchd jobs separate too.
public enum CullBuild: String, CaseIterable, Sendable {
    case release = "dev.melkey.Cull"
    case preview = "dev.melkey.CullPreview"

    public static let current = Self(rawValue: Bundle.main.bundleIdentifier ?? "") ?? .release

    public var name: String { self == .preview ? "Cull Preview" : "Cull" }
    public var support: URL { .applicationSupportDirectory.appending(path: name) }
    public var log: URL { .libraryDirectory.appending(path: "Logs/\(name)/activity.log") }
    var reminderLabel: String { rawValue + ".nudge" }
    var signingAlertsLabel: String { rawValue + ".signing-alerts" }

    static func ownsApp(at url: URL, identifier: String?) -> Bool {
        url == Bundle.main.bundleURL || allCases.contains { $0.rawValue.lowercased() == identifier?.lowercased() }
    }

    // Both apps are hidden from the inventory, so a namesake must never claim their files.
    static let protectedNames = Set(allCases.flatMap {
        [$0.name, $0.rawValue, $0.reminderLabel, $0.signingAlertsLabel]
    }.map { $0.lowercased() })
}

extension AppInfo {
    public var isCull: Bool { CullBuild.ownsApp(at: url, identifier: bundleID) }
}
