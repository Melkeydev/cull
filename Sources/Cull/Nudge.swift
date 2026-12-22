import CullCore
import Foundation
@preconcurrency import UserNotifications

/// The opt-in monthly reminder, on the app's side: asking for permission, registering the launchd
/// job, and what that job does when it runs.
enum Nudge {
    static let idleDays = 180
    static let idleLabel = "6 months"

    static var isInstalled: Bool { FileManager.default.fileExists(atPath: NudgeAgent.plistURL.path) }
    private static var executable: String { Bundle.main.executablePath ?? CommandLine.arguments[0] }
    private static var domain: String { "gui/\(getuid())" }

    /// Turns the reminder on. Returns nil, or a sentence saying why it could not.
    static func enable() async -> String? {
        guard Bundle.main.bundleIdentifier != nil else {
            return "The reminder needs \(CullBuild.current.name) to be running as an app."
        }
        let isAllowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])) ?? false
        guard isAllowed else {
            return "Notifications are off for \(CullBuild.current.name). Allow them in System Settings, then turn this on again."
        }
        return install() ? nil : "macOS did not accept the reminder job."
    }

    static func disable() {
        launchctl("bootout", "\(domain)/\(NudgeAgent.label)")
        try? FileManager.default.removeItem(at: NudgeAgent.plistURL)
    }

    /// If Cull has moved since the reminder was set up, points the job at where it is now.
    static func refresh() {
        let job = (try? Data(contentsOf: NudgeAgent.plistURL))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }
        if (job?["ProgramArguments"] as? [String])?.first != executable { _ = install() }
    }

    private static func install() -> Bool {
        do {
            try FileManager.default.createDirectory(
                at: NudgeAgent.plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try NudgeAgent.plist(executable: executable).write(to: NudgeAgent.plistURL, options: .atomic)
        } catch {
            return false
        }
        launchctl("bootout", "\(domain)/\(NudgeAgent.label)")  // replaces a job loaded from an older copy
        return launchctl("bootstrap", domain, NudgeAgent.plistURL.path) == 0
    }

    /// `Cull --nudge`, run by launchd: one notification if apps have gone unused, otherwise silence.
    static func run() async {
        var scanner = AppScanner()
        if UserDefaults.standard.bool(forKey: Preference.history), let history = try? UsageHistory.read() {
            scanner.history = history
        }
        let installed = scanner.scan().filter { !$0.isCull }
        let policy = RemovalPolicy()
        let eligible = Set(installed.filter { $0.usage != .running && policy.permitsApp($0.url) }.map(\.id))
        let apps = AppInventory(installed).suggestions(eligible: eligible)
        guard let message = NudgeAgent.message(
            for: apps, idleDays: idleDays, idleLabel: idleLabel, excluding: Preference.keptApps
        ) else {
            say("No apps to suggest after \(idleLabel).")
            return
        }
        print(message.title, message.body, separator: "\n")

        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else {
            say("Notifications are not allowed for \(CullBuild.current.name), so none was posted.")
            return
        }
        if Preference.keepsLog { ActivityLog().record(.reminder, "Notification posted: \(message.title) \(message.body)") }
        let content = UNMutableNotificationContent()
        content.title = message.title
        content.body = message.body
        try? await center.add(UNNotificationRequest(identifier: NudgeAgent.label, content: content, trigger: nil))
    }

    /// Why the reminder stayed quiet, to whoever ran it by hand and to the log.
    private static func say(_ reason: String) {
        print(reason)
        if Preference.keepsLog { ActivityLog().record(.reminder, reason) }
    }

    @discardableResult
    private static func launchctl(_ arguments: String...) -> Int32 {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
