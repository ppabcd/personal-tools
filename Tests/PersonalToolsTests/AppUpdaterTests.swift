import CryptoKit
import XCTest
@testable import PersonalTools

final class AppUpdaterTests: XCTestCase {
    func testVersionsCompareNumberByNumber() throws {
        let older = try XCTUnwrap(AppVersion("0.1.9"))
        let newer = try XCTUnwrap(AppVersion("v0.1.10"))
        XCTAssertLessThan(older, newer)
        XCTAssertEqual(AppVersion("1.0"), AppVersion("1.0.0"))
        XCTAssertNil(AppVersion("1.x"))
        XCTAssertNil(AppVersion("-1.0"))
    }

    func testOnlyTheReleaseKeyCanSignAnUpdate() {
        let diskImage = Data("pretend disk image".utf8)
        let otherKey = Curve25519.Signing.PrivateKey()
        let forged = (try? otherKey.signature(for: diskImage).base64EncodedString()) ?? ""
        XCTAssertFalse(ReleaseSigningKey.isValidSignature(forged, of: diskImage))
        XCTAssertFalse(ReleaseSigningKey.isValidSignature("not base64", of: diskImage))
        XCTAssertFalse(ReleaseSigningKey.isValidSignature("", of: diskImage))
    }
}
