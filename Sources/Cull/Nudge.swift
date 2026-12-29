import CullCore
import Foundation
@preconcurrency import UserNotifications

/// The optional monthly reminder runs once and exits.
enum Nudge {
    static let idleDays = 180
    static let idleLabel = "6 months"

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
}
