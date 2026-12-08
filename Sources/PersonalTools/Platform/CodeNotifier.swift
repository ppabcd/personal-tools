import AppKit
import UserNotifications

/// One notification per incoming code. Clicking it, or its Copy button, copies the code.
@MainActor
final class CodeNotifier: NSObject, UNUserNotificationCenterDelegate {
    private static let categoryID = "personal-tools.email-code"
    nonisolated private static let updateCategoryID = "personal-tools.update"
    nonisolated private static let installActionID = "install-update"
    private static let copyActionID = "copy-code"
    nonisolated private static let codeKey = "code"
    nonisolated private static let linkKey = "link"

    private let center = UNUserNotificationCenter.current()
    /// Called with the code's ID after it was copied (or its link opened) from a notification.
    var onUsed: ((String) -> Void)?
    /// Called when the owner picks "Install" on an update notification.
    var onInstallUpdate: (() -> Void)?

    override init() {
        super.init()
        center.delegate = self
        let copyAction = UNNotificationAction(identifier: Self.copyActionID, title: "Copy Code")
        let installAction = UNNotificationAction(identifier: Self.installActionID, title: "Install")
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.updateCategoryID, actions: [installAction], intentIdentifiers: []),
            // When previews are hidden (on the lock screen, by default), show this instead of the code.
            UNNotificationCategory(
                identifier: Self.categoryID, actions: [copyAction], intentIdentifiers: [],
                hiddenPreviewsBodyPlaceholder: "Verification code received", options: []
            ),
        ])
    }

    func requestPermission() async -> Bool {
        do {
            return try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            NSLog("Notification permission request failed: \(error.localizedDescription)")
            return false
        }
    }

    func announce(_ emailCode: EmailCode) {
        let content = UNMutableNotificationContent()
        content.title = emailCode.sender
        content.subtitle = emailCode.subject
        content.body = body(for: emailCode)
        content.userInfo = [Self.codeKey: emailCode.code, Self.linkKey: emailCode.confirmationLink?.absoluteString]
            .compactMapValues { $0 }
        content.categoryIdentifier = Self.categoryID
        content.sound = .default
        center.add(UNNotificationRequest(identifier: emailCode.id, content: content, trigger: nil))
    }

    func announceUpdate(to version: String) {
        let content = UNMutableNotificationContent()
        content.title = "Personal Tools \(version) is available"
        content.body = "Choose Install, or open Settings in Personal Tools to see what's new."
        content.categoryIdentifier = Self.updateCategoryID
        center.add(UNNotificationRequest(identifier: "update-\(version)", content: content, trigger: nil))
    }

    private func body(for emailCode: EmailCode) -> String {
        if let readable = emailCode.readableCode { return "\(readable)  ·  Click to copy" }
        if emailCode.confirmationLink != nil { return "Click to open the confirmation link." }
        return "No code found in this email."
    }

    /// Used or expired codes shouldn't linger in Notification Center.
    func withdraw(_ codeIDs: [String]) {
        center.removeDeliveredNotifications(withIdentifiers: codeIDs)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.notification.request.content.categoryIdentifier == Self.updateCategoryID {
            let chosenInstall = response.actionIdentifier == Self.installActionID
            Task { @MainActor in if chosenInstall { self.onInstallUpdate?() } }
            return completionHandler()
        }
        let payload = response.notification.request.content.userInfo
        let code = payload[Self.codeKey] as? String
        let link = EmailCode.confirmationLink(from: payload[Self.linkKey] as? String)
        let notificationID = response.notification.request.identifier
        Task { @MainActor in
            if let code {
                SensitiveClipboard.copy(code)
            } else if let link {
                NSWorkspace.shared.open(link)
            }
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [notificationID])
            self.onUsed?(notificationID)
        }
        completionHandler()
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
