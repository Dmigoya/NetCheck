import Foundation
import UserNotifications

/// What a notification can offer to do when the user acts on it.
enum NotificationAction: String, CaseIterable {
    case enableRetry
    case openPortal

    /// Notifications that offer this action share one category.
    var categoryIdentifier: String { "offers." + rawValue }

    var title: String {
        switch self {
        case .enableRetry: return String(localized: "Turn on automatic retry")
        case .openPortal: return String(localized: "Open portal page")
        }
    }

    /// Whether clicking the notification itself, not just its button, runs the action.
    var runsOnPlainClick: Bool {
        switch self {
        case .enableRetry: return false
        case .openPortal: return true
        }
    }
}

/// The part of the notifier the app model depends on, so tests can replace it.
@MainActor
protocol Notifying: AnyObject {
    /// - Parameter action: adds a button for it to the notification.
    func post(title: String, body: String, offering action: NotificationAction?)
    func setHandler(for action: NotificationAction, _ handler: @escaping () -> Void)
}

/// Posts local notifications through Notification Center.
final class Notifier: NSObject, Notifying, UNUserNotificationCenterDelegate {
    @MainActor static let shared = Notifier()

    @MainActor private var handlers: [NotificationAction: () -> Void] = [:]
    /// Actions requested before their handler existed (the click itself may launch the app).
    @MainActor private var pendingActions: Set<NotificationAction> = []

    /// Notification Center needs an app bundle; it is unavailable when the bare
    /// executable is run from the build folder.
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
    }

    @MainActor
    func activate() {
        guard let center else { return }
        center.delegate = self

        let categories = NotificationAction.allCases.map { action in
            UNNotificationCategory(
                identifier: action.categoryIdentifier,
                // No `.foreground` option: the button works without bringing the app forward.
                actions: [UNNotificationAction(identifier: action.rawValue, title: action.title, options: [])],
                intentIdentifiers: [],
                options: []
            )
        }
        center.setNotificationCategories(Set(categories))
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    @MainActor
    func setHandler(for action: NotificationAction, _ handler: @escaping () -> Void) {
        handlers[action] = handler
        if pendingActions.remove(action) != nil {
            handler()
        }
    }

    @MainActor
    func post(title: String, body: String, offering action: NotificationAction?) {
        guard let center else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        if let action {
            content.categoryIdentifier = action.categoryIdentifier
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
        let category = response.notification.request.content.categoryIdentifier
        let action: NotificationAction?
        if let pressed = NotificationAction(rawValue: response.actionIdentifier) {
            action = pressed
        } else if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            action = NotificationAction.allCases.first { $0.categoryIdentifier == category && $0.runsOnPlainClick }
        } else {
            action = nil
        }
        guard let action else { return }

        await MainActor.run {
            if let handler = handlers[action] {
                handler()
            } else {
                pendingActions.insert(action)
            }
        }
    }
}
