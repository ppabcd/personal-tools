import XCTest
@testable import PersonalTools

@MainActor
final class CodeNotificationTests: XCTestCase {
    private let emailCode = EmailCode(
        id: "1", sender: "Example", subject: "482913 is your code", code: "482913",
        confirmationLink: nil, receivedAt: Date(), expiresAt: Date().addingTimeInterval(600)
    )

    func testALockedAppNeverShowsTheCodeOrTheSubject() {
        let content = CodeNotifier.notificationContent(for: emailCode, concealed: true)
        let shown = [content.title, content.subtitle, content.body].joined(separator: " ")
        XCTAssertFalse(shown.contains("482"), shown)
        XCTAssertTrue(content.userInfo.isEmpty, "the code must not be stored in the notification")
        XCTAssertTrue(content.body.contains("unlock"))
    }

    func testAnUnlockedAppShowsTheCode() {
        let content = CodeNotifier.notificationContent(for: emailCode, concealed: false)
        XCTAssertTrue(content.body.contains("482 913"))
        XCTAssertTrue(content.userInfo.isEmpty)
    }
}

@MainActor
final class AppLockIdleTests: XCTestCase {
    func testAnIdleCheckDoesNotCountAsActivity() {
        let lock = AppLock(authenticator: DeviceOwnerAuthenticator(), requirement: AlwaysRequired())
        lock.lockIfIdle()
        XCTAssertTrue(lock.isLocked)
    }
}

private final class AlwaysRequired: LockRequirementStore {
    func isLockRequired() -> Bool { true }
    func setLockRequired(_ isRequired: Bool) throws {}
}
