import Compression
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

    /// Sealed by the v2 Worker: the whole email, deflated; the Mac finds the code itself.
    private let workerSealedMail = """
    {"id":"d2","receivedAt":1765000000000,"expiresAt":1765000600000,"envelope":{"v":2,
    "epk":"mkAm7H8rCMzVLQeJOi0vsUByhIOS1yTrYsh4SqNtTis=","nonce":"njuC2TNLLWTIN1m+",
    "ct":"2swsnnt3VjoOrLBSCaZllHVAuHNymBvx/l1QesGGwfGLhFPTPXzMXoCtp8P4cbQgZ41CJEMMwM+P4xcgfodl+Xl6mgNqebtoMI3ObgFCRDQ1S4zo0KBt1OzVGa+/oM0GCYGje/TWiYIgny5a4Y3KtlfIg9X2HTF3ZywMWBBqPFrfsyaMczZssEqRoQ0iSlowTLIUxp2vMjjBCGkujPD7hQAt1WVwURXgwCfLP3l+o53RLP6d8tWvpfuemZlmS6IHbuVud4YVBeOyCVn74Tg75PfLNBtQdpe1P2IIt7Nhf6n3WTdlfavmKuwfz3g34EjrPt6D3ASYVBamRK5fvRz/SkFoYIIm5bL6ZfjQMr9NCPur4XnHg//xu0LeURCWgT9D4ug="}}
    """

    func testReadsTheWholeEmailTheV2WorkerSealed() throws {
        let delivery = try JSONDecoder().decode(RelayDelivery.self, from: Data(workerSealedMail.utf8))
        let contents = try EmailCodeCipher.open(delivery.envelope, with: recipientKey())
        XCTAssertEqual(contents, EmailCodeContents(
            sender: "Dicoding Indonesia", subject: "Kode verifikasi", code: "482913", receivedAt: 1_765_000_000_000
        ))
    }

    /// 256 KB of control bytes, each written by the Worker's JSON as `\u0001`: the worst a full-size email can inflate to.
    func testInflatesAWorstCaseFullSizeEmail() throws {
        let worstCase = Data(repeating: 0x5C, count: 256 * 1024 * 6 + 64)
        var deflated = Data(count: worstCase.count)
        let written = deflated.withUnsafeMutableBytes { target in
            worstCase.withUnsafeBytes { source in
                compression_encode_buffer(
                    target.bindMemory(to: UInt8.self).baseAddress!, worstCase.count,
                    source.bindMemory(to: UInt8.self).baseAddress!, worstCase.count, nil, COMPRESSION_ZLIB
                )
            }
        }
        XCTAssertEqual(try EmailCodeCipher.inflate(deflated.prefix(written)).count, worstCase.count)
    }

    func testInflateRefusesGarbage() {
        XCTAssertThrowsError(try EmailCodeCipher.inflate(Data()))
        XCTAssertThrowsError(try EmailCodeCipher.inflate(Data([0xFF, 0xFF, 0xFF])))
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
