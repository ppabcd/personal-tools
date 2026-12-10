import AppKit
import UserNotifications

/// Lets the notifier respect the app lock: whether codes may be shown now, and asking the owner.
struct NotificationAccessGate {
    let isLocked: @MainActor () -> Bool
    let unlock: @MainActor (_ reason: String) async -> Bool
}

/// One notification per incoming code. Clicking it, or its Copy button, copies the code, after
/// Touch ID when the app is locked. While locked the notification doesn't show the code or the
/// subject (which often holds it), and the code is never stored in the notification itself.
@MainActor
final class CodeNotifier: NSObject, UNUserNotificationCenterDelegate {
    private static let categoryID = "personal-tools.email-code"
    nonisolated private static let updateCategoryID = "personal-tools.update"
    nonisolated private static let installActionID = "install-update"
    private static let copyActionID = "copy-code"

    private let center = UNUserNotificationCenter.current()
    /// Called with the code's ID after it was copied (or its link opened) from a notification.
    var onUsed: ((String) -> Void)?
    /// Called when the owner picks "Install" on an update notification.
    var onInstallUpdate: (() -> Void)?
    var accessGate = NotificationAccessGate(isLocked: { false }, unlock: { _ in true })
    /// Codes with a notification out, kept in memory only.
    private var announced: [String: EmailCode] = [:]
    /// Notifications replaced by a concealed copy go to Notification Center without a new banner.
    nonisolated(unsafe) private var silentlyReplacedIDs: Set<String> = []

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
        announced[emailCode.id] = emailCode
        let content = Self.notificationContent(for: emailCode, concealed: accessGate.isLocked())
        content.sound = .default
        center.add(UNNotificationRequest(identifier: emailCode.id, content: content, trigger: nil))
    }

    /// Called when the app locks: codes already showing in Notification Center are hidden again.
    func concealAnnounced() {
        Task {
            let stillShown = Set(await center.deliveredNotifications().map(\.request.identifier))
            replaceConcealed(announced.values.filter { stillShown.contains($0.id) })
        }
    }

    private func replaceConcealed(_ emailCodes: [EmailCode]) {
        for emailCode in emailCodes {
            silentlyReplacedIDs.insert(emailCode.id)
            let content = Self.notificationContent(for: emailCode, concealed: true)
            center.add(UNNotificationRequest(identifier: emailCode.id, content: content, trigger: nil))
        }
    }

    static func notificationContent(for emailCode: EmailCode, concealed: Bool) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = emailCode.sender
        content.subtitle = concealed ? "" : emailCode.subject
        content.body = concealed ? concealedBody(for: emailCode) : body(for: emailCode)
        content.categoryIdentifier = Self.categoryID
        return content
    }

    private static func concealedBody(for emailCode: EmailCode) -> String {
        if emailCode.readableCode != nil { return "Code received  ·  Click to unlock and copy" }
        if emailCode.confirmationLink != nil { return "Confirmation link received  ·  Click to unlock and open" }
        return "Email received  ·  Unlock Personal Tools to see it"
    }

    func announceUpdate(to version: String) {
        let content = UNMutableNotificationContent()
        content.title = "Personal Tools \(version) is available"
        content.body = "Choose Install, or open Settings in Personal Tools to see what's new."
        content.categoryIdentifier = Self.updateCategoryID
        center.add(UNNotificationRequest(identifier: "update-\(version)", content: content, trigger: nil))
    }

    private static func body(for emailCode: EmailCode) -> String {
        if let readable = emailCode.readableCode { return "\(readable)  ·  Click to copy" }
        if emailCode.confirmationLink != nil { return "Click to open the confirmation link." }
        return "No code found in this email."
    }

    /// Used or expired codes shouldn't linger in Notification Center.
    func withdraw(_ codeIDs: [String]) {
        codeIDs.forEach { announced[$0] = nil }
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
        let notificationID = response.notification.request.identifier
        Task { @MainActor in await self.use(notificationID) }
        completionHandler()
    }

    /// Copies the code (or opens the link) only once the app is unlocked.
    private func use(_ notificationID: String) async {
        guard let emailCode = announced[notificationID] else { return }
        if accessGate.isLocked() {
            guard await accessGate.unlock("copy the code from \(emailCode.sender)") else { return }
        }
        if let code = emailCode.code {
            SensitiveClipboard.copy(code)
        } else if let link = emailCode.confirmationLink {
            NSWorkspace.shared.open(link)
        }
        withdraw([notificationID])
        onUsed?(notificationID)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let isReplacement = silentlyReplacedIDs.remove(notification.request.identifier) != nil
        completionHandler(isReplacement ? [.list] : [.banner, .sound])
    }
}
