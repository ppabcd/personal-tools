import XCTest
@testable import PersonalTools

final class OTPImportTests: XCTestCase {
    private let helloSecret = Data([0x48, 0x65, 0x6C, 0x6C, 0x6F, 0x21, 0xDE, 0xAD, 0xBE, 0xEF])

    func testBase32DecodesKnownSecret() {
        XCTAssertEqual(Base32.decode("JBSWY3DPEHPK3PXP"), helloSecret)
        XCTAssertEqual(Base32.decode("jbsw y3dp-ehpk 3pxp"), helloSecret)
    }

    func testBase32RejectsInvalidSymbols() {
        XCTAssertNil(Base32.decode("JBSWY3DP1"))
        XCTAssertNil(Base32.decode("   "))
    }

    func testOTPAuthLinkReadsLabelAndSettings() throws {
        let link = "otpauth://totp/ACME%20Co:john@example.com?secret=JBSWY3DPEHPK3PXP"
            + "&issuer=ACME%20Co&algorithm=SHA256&digits=8&period=60"
        let account = try XCTUnwrap(OTPImport.accounts(from: link).first)
        XCTAssertEqual(account.label, AccountLabel(issuer: "ACME Co", name: "john@example.com"))
        XCTAssertEqual(account.secret, helloSecret)
        XCTAssertEqual(account.algorithm, .sha256)
        XCTAssertEqual(account.digits, 8)
        XCTAssertEqual(account.period, 60)
    }

    func testOTPAuthLinkRejectsHOTP() {
        let link = "otpauth://hotp/Example?secret=JBSWY3DPEHPK3PXP&counter=0"
        XCTAssertThrowsError(try OTPImport.accounts(from: link))
    }

    func testOTPAuthLinkRejectsMissingSecret() {
        XCTAssertThrowsError(try OTPImport.accounts(from: "otpauth://totp/Example")) { error in
            XCTAssertEqual(error as? OTPImportError, .invalidSecret)
        }
    }

    func testBareSecretNeedsAName() {
        XCTAssertThrowsError(try OTPImport.accounts(from: "JBSWY3DPEHPK3PXP")) { error in
            XCTAssertEqual(error as? OTPImportError, .missingName)
        }
    }

    func testBareSecretUsesManualLabel() throws {
        let label = AccountLabel(issuer: " GitHub ", name: "")
        let account = try XCTUnwrap(OTPImport.accounts(from: "JBSWY3DPEHPK3PXP", manualLabel: label).first)
        XCTAssertEqual(account.title, "GitHub")
    }

    func testMigrationExportReadsTOTPAndSkipsHOTP() throws {
        let totpEntry = MigrationEntry(secret: helloSecret, name: "GitHub:alex", issuer: "GitHub", type: 2)
        let hotpEntry = MigrationEntry(secret: Data([1, 2, 3]), name: "Old", issuer: "", type: 1)
        let accounts = try OTPImport.accounts(from: migrationLink(for: [totpEntry, hotpEntry]))
        XCTAssertEqual(accounts.count, 1)
        XCTAssertEqual(accounts[0].label, AccountLabel(issuer: "GitHub", name: "alex"))
        XCTAssertEqual(accounts[0].secret, helloSecret)
    }

    func testMigrationExportRejectsTruncatedPayload() {
        let link = "otpauth-migration://offline?data=CgoKBUhlbGxv"
        XCTAssertThrowsError(try OTPImport.accounts(from: link))
    }

    private func migrationLink(for entries: [MigrationEntry]) -> String {
        let payload = entries.reduce(Data()) { $0 + ProtobufFixture.lengthDelimited(field: 1, $1.encoded) }
        let encoded = payload.base64EncodedString()
            .addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return "otpauth-migration://offline?data=\(encoded)"
    }

    func testPeriodsOutsideFiveMinutesAreRefused() {
        XCTAssertThrowsError(try OTPImport.accounts(from: "otpauth://totp/X:a?secret=JBSWY3DPEHPK3PXP&period=99999999"))
        XCTAssertThrowsError(try OTPImport.accounts(from: "otpauth://totp/X:a?secret=JBSWY3DPEHPK3PXP&period=0"))
        XCTAssertEqual(try OTPImport.accounts(from: "otpauth://totp/X:a?secret=JBSWY3DPEHPK3PXP&period=60").first?.period, 60)
    }

    func testStoredAccountsWithImpossibleDigitsAreRefused() {
        let saved = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","issuer":"X","name":"a","#
            + #""secret":"SGVsbG8=","digits":19,"period":30,"algorithm":"sha1"}"#
        XCTAssertThrowsError(try JSONDecoder().decode(OTPAccount.self, from: Data(saved.utf8)))
    }

    func testVeryLongInputIsRefused() {
        XCTAssertThrowsError(try OTPImport.accounts(from: String(repeating: "A", count: 70_000)))
    }
}

private struct MigrationEntry {
    let secret: Data
    let name: String
    let issuer: String
    let type: UInt8

    var encoded: Data {
        ProtobufFixture.lengthDelimited(field: 1, secret)
            + ProtobufFixture.lengthDelimited(field: 2, Data(name.utf8))
            + ProtobufFixture.lengthDelimited(field: 3, Data(issuer.utf8))
            + Data([6 << 3, type])
    }
}

private enum ProtobufFixture {
    static func lengthDelimited(field: UInt8, _ value: Data) -> Data {
        Data([field << 3 | 2, UInt8(value.count)]) + value
    }
}
