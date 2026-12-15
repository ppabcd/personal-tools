import XCTest
@testable import PersonalTools

final class BackupCipherTests: XCTestCase {
    private let accounts = [
        OTPAccount(label: AccountLabel(issuer: "GitHub", name: "alex"), secret: Data([1, 2, 3, 4])),
    ]

    func testSealedBackupOpensWithTheSameKey() throws {
        let key = BackupKey.generate()
        let blob = try BackupCipher.seal(BackupContents(accounts: accounts), with: key, at: Date())
        XCTAssertEqual(try BackupCipher.open(blob, with: key).accounts, accounts)
    }

    func testCiphertextDoesNotContainTheAccountNames() throws {
        let blob = try BackupCipher.seal(BackupContents(accounts: accounts), with: BackupKey.generate(), at: Date())
        XCTAssertNil(blob.range(of: Data("GitHub".utf8)))
    }

    func testWrongKeyIsRejected() throws {
        let blob = try BackupCipher.seal(BackupContents(accounts: accounts), with: BackupKey.generate(), at: Date())
        XCTAssertThrowsError(try BackupCipher.open(blob, with: BackupKey.generate())) { error in
            XCTAssertEqual(error as? BackupError, .wrongKeyOrDamaged)
        }
    }

    func testBackupsMadeBeforeSecretsExistedStillOpen() throws {
        struct OlderPayload: Encodable {
            let createdAt: Date
            let accounts: [OTPAccount]
        }
        let encoded = try JSONEncoder().encode(OlderPayload(createdAt: Date(), accounts: accounts))
        let payload = try JSONDecoder().decode(BackupCipher.Payload.self, from: encoded)
        XCTAssertEqual(payload.contents, BackupContents(accounts: accounts))
    }

    func testTamperedBackupIsRejected() throws {
        let key = BackupKey.generate()
        var blob = try BackupCipher.seal(BackupContents(accounts: accounts), with: key, at: Date())
        blob[blob.count - 20] ^= 0x01
        XCTAssertThrowsError(try BackupCipher.open(blob, with: key)) { error in
            XCTAssertEqual(error as? BackupError, .wrongKeyOrDamaged)
        }
    }

    func testForeignFileIsRejected() {
        XCTAssertThrowsError(try BackupCipher.open(Data("hello".utf8), with: BackupKey.generate())) { error in
            XCTAssertEqual(error as? BackupError, .unrecognizedFormat)
        }
    }

    func testRecoveryTextRoundTrips() throws {
        let key = BackupKey.generate()
        let text = key.recoveryText
        XCTAssertEqual(text.split(separator: "-").count, 13)
        XCTAssertEqual(try BackupKey(recoveryText: text.lowercased()).rawBytes, key.rawBytes)
    }

    func testShortRecoveryTextIsRejected() {
        XCTAssertThrowsError(try BackupKey(recoveryText: "ABCD-EFGH")) { error in
            XCTAssertEqual(error as? BackupError, .invalidRecoveryKey)
        }
    }

    func testBase32EncodeRoundTrips() {
        let bytes = Data((0..<32).map { UInt8($0 * 7 % 256) })
        XCTAssertEqual(Base32.decode(Base32.encode(bytes)), bytes)
        XCTAssertEqual(Base32.encode(Data("Hello!".utf8) + Data([0xDE, 0xAD, 0xBE, 0xEF])), "JBSWY3DPEHPK3PXP")
    }

    func testCredentialsRejectHostInjection() {
        let credentials = R2Credentials(
            accountID: "evil.example.com/x", bucket: "backups", accessKeyID: "id", secretAccessKey: "secret"
        )
        XCTAssertThrowsError(try credentials.validated())
    }

    func testCredentialsAreTrimmedAndLowercased() throws {
        let credentials = R2Credentials(
            accountID: " 0123456789ABCDEF0123456789ABCDEF ", bucket: "my-backups ",
            accessKeyID: " id", secretAccessKey: "secret "
        )
        let validated = try credentials.validated()
        XCTAssertEqual(validated.endpointHost, "0123456789abcdef0123456789abcdef.r2.cloudflarestorage.com")
        XCTAssertEqual(validated.bucket, "my-backups")
    }
}
