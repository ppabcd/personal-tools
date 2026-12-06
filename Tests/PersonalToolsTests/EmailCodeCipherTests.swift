import CryptoKit
import XCTest
@testable import PersonalTools

/// The envelope below was sealed by worker/src/seal.js (WebCrypto in Node) with a throwaway key.
/// If either side changes its format, this interop test is what catches it.
final class EmailCodeCipherTests: XCTestCase {
    private let privateKeyBase64 = "2GwzIs437y5fjWkw3hZuvre2CvrlmVGNZcSf0yGH3FY="
    private let workerSealedDelivery = """
    {"id":"d1","receivedAt":1765000000000,"expiresAt":1765000600000,"envelope":{"v":1,
    "epk":"jNnL0h1ySfSzmD4fctm0oLGXfEGN8EJUOLgOzYcuxkk=","nonce":"f/Ad08ewWpPD5CnQ",
    "ct":"rFETbCMHH+FF2YuOf4xKJ1MAOhmlSxy8yQMOw1n0eXaAPrmOSKiwInLMoL9+xeQp2neX8DzCLS5qd/18NtPR1Elpyh2cJRBu1PwVJ6nu/kn09/FAsuXCJBiwCHPv2s63+DuS3pPG4JT0jOqY"}}
    """

    func testOpensWhatTheWorkerSealed() throws {
        let contents = try EmailCodeCipher.open(delivery().envelope, with: recipientKey())
        XCTAssertEqual(contents, EmailCodeContents(
            sender: "Dicoding", subject: "Kode verifikasi", code: "482913", receivedAt: 1_765_000_000_000
        ))
    }

    func testOuterTimesCannotKeepACodeListedLonger() throws {
        let contents = try EmailCodeCipher.open(delivery().envelope, with: recipientKey())
        let stretched = try JSONDecoder().decode(RelayDelivery.self, from: Data(workerSealedDelivery
            .replacingOccurrences(of: "\"expiresAt\":1765000600000", with: "\"expiresAt\":9765000600000").utf8))
        let emailCode = EmailCode(delivery: stretched, contents: contents)
        XCTAssertEqual(emailCode.expiresAt, Date(timeIntervalSince1970: 1_765_000_600))
    }

    func testConfirmationLinksMustPointAtGoogleMailSettings() {
        XCTAssertNotNil(EmailCode.confirmationLink(from: "https://mail.google.com/mail/vf-abc"))
        XCTAssertNil(EmailCode.confirmationLink(from: "https://mail.google.com/a/other"))
        XCTAssertNil(EmailCode.confirmationLink(from: "https://mail.google.com.evil.test/mail/x"))
    }

    func testAnotherMacCannotOpenIt() throws {
        XCTAssertThrowsError(try EmailCodeCipher.open(delivery().envelope, with: Curve25519.KeyAgreement.PrivateKey())) {
            XCTAssertEqual($0 as? EmailRelayError, .unreadableDelivery)
        }
    }

    private func recipientKey() throws -> Curve25519.KeyAgreement.PrivateKey {
        try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: XCTUnwrap(Data(base64Encoded: privateKeyBase64)))
    }

    private func delivery() throws -> RelayDelivery {
        try JSONDecoder().decode(RelayDelivery.self, from: Data(workerSealedDelivery.utf8))
    }
}

final class EmailCodeConfirmationLinkTests: XCTestCase {
    func testOnlyGoogleMailSettingsLinksAreKept() {
        XCTAssertNotNil(EmailCode.confirmationLink(from: "https://mail-settings.google.com/mail/vf-abc"))
        XCTAssertNil(EmailCode.confirmationLink(from: "http://mail-settings.google.com/mail/vf-abc"))
        XCTAssertNil(EmailCode.confirmationLink(from: "https://mail-settings.google.com.evil.test/mail/x"))
        XCTAssertNil(EmailCode.confirmationLink(from: "https://evil.test/?u=https://mail.google.com"))
        XCTAssertNil(EmailCode.confirmationLink(from: nil))
    }
}
