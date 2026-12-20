import Foundation
import UserNotifications

/// Posts local notifications through Notification Center.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()

    private enum Category {
        /// Offline notifications that offer to switch on automatic retry.
        static let offersRetry = "offersRetry"
    }

    private enum Action {
        static let enableRetry = "enableRetry"
    }

    /// Called when the user presses "Turn on automatic retry" on a notification.
    @MainActor var onEnableRetry: (() -> Void)? {
        didSet {
            // The button can be pressed before the app model exists (the press
            // itself may launch the app), so a pending request is delivered late.
            if enableRetryIsPending, let onEnableRetry {
                enableRetryIsPending = false
                onEnableRetry()
            }
        }
    }

    @MainActor private var enableRetryIsPending = false

    /// Notification Center needs an app bundle; it is unavailable when the bare
    /// executable is run from the build folder.
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
    }

    func activate() {
        guard let center else { return }
        center.delegate = self

        // No `.foreground` option: the button works without bringing the app forward.
        let enableRetry = UNNotificationAction(
            identifier: Action.enableRetry,
            title: String(localized: "Turn on automatic retry"),
            options: []
        )
        let offersRetry = UNNotificationCategory(
            identifier: Category.offersRetry,
            actions: [enableRetry],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([offersRetry])
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// - Parameter offersRetry: adds the "Turn on automatic retry" button.
    func post(title: String, body: String, offersRetry: Bool = false) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if offersRetry {
            content.categoryIdentifier = Category.offersRetry
        }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        center.add(request)
    }

    // Show the banner even though the app that posts it is running.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == Action.enableRetry else { return }
        await MainActor.run {
            if let onEnableRetry {
                onEnableRetry()
            } else {
                enableRetryIsPending = true
            }
        }
    }
}
