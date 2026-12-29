import CullCore
import Foundation
@preconcurrency import UserNotifications

/// The daily job uses only installed apps. It needs no Screen Time, usage log,
/// file sizes, removal permissions or interactive session with an agent.
enum SigningMonitor {
    private static let job = NotificationJob.signingAlerts
    private static var enabled: Bool {
        UserDefaults.standard.bool(forKey: Preference.signingAlerts) && job.isCurrent
    }

    static func run() async {
        guard enabled else { return }
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else {
            report("Signing alerts skipped because notifications are off.")
            return
        }
        guard enabled else { return }
        let apps = AppScanner.signingTargets()
        let previous = UserDefaults.standard.dictionary(forKey: Preference.notified) as? [String: String] ?? [:]
        do {
            let next = try await SigningAlerts.run(apps: apps, notified: previous, enabled: { enabled }) { notice in
                let content = UNMutableNotificationContent()
                content.title = notice.title
                content.body = notice.body
                let request = UNNotificationRequest(identifier: job.label, content: content, trigger: nil)
                try await UNUserNotificationCenter.current().add(request)
                report(notice.title)
            }
            guard enabled else { return }
            UserDefaults.standard.set(next, forKey: Preference.notified)
            report("Daily signing check completed for \(apps.count) app bundles.")
        } catch {
            report("Couldn’t finish signing alerts. Open Security to check again.")
        }
    }

    private static func report(_ text: String) {
        if Preference.keepsLog { ActivityLog().record(.security, text) }
    }
}
