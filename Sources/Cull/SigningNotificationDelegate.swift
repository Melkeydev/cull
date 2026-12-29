import AppKit
import CullCore
@preconcurrency import UserNotifications

/// A click requests a fresh Security view. Notification content can never pick a
/// file, change the remembered team or dismiss an open sheet.
@MainActor
final class SigningNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = SigningNotificationDelegate()
    private weak var model: AppModel?

    func connect(_ model: AppModel) {
        guard Bundle.main.bundleIdentifier == CullBuild.current.rawValue else { return }
        self.model = model
        UNUserNotificationCenter.current().delegate = self
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              response.notification.request.identifier == NotificationJob.signingAlerts.label else { return }
        await MainActor.run {
            model?.signingReviewRequested = true
            NSApplication.shared.activate()
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        notification.request.identifier == NotificationJob.signingAlerts.label ? [.banner, .list] : []
    }
}
