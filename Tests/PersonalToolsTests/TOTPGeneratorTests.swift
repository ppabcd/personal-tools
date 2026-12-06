import XCTest
@testable import PersonalTools

/// Test vectors from RFC 6238, Appendix B.
final class TOTPGeneratorTests: XCTestCase {
    private let sha1Seed = Data("12345678901234567890".utf8)
    private let sha256Seed = Data("12345678901234567890123456789012".utf8)
    private let sha512Seed = Data(
        "1234567890123456789012345678901234567890123456789012345678901234".utf8
    )

    func testSHA1Vectors() {
        assertCodes(seed: sha1Seed, algorithm: .sha1, expected: [
            59: "94287082", 1_111_111_109: "07081804", 1_234_567_890: "89005924", 20_000_000_000: "65353130",
        ])
    }

    func testSHA256Vectors() {
        assertCodes(seed: sha256Seed, algorithm: .sha256, expected: [
            59: "46119246", 1_111_111_109: "68084774", 1_234_567_890: "91819424", 20_000_000_000: "77737706",
        ])
    }

    func testSHA512Vectors() {
        assertCodes(seed: sha512Seed, algorithm: .sha512, expected: [
            59: "90693936", 1_111_111_109: "25091201", 1_234_567_890: "93441116", 20_000_000_000: "47863826",
        ])
    }

    func testSixDigitCodeKeepsLeadingZeros() {
        var account = OTPAccount(label: .empty, secret: sha1Seed)
        account.algorithm = .sha1
        XCTAssertEqual(account.code(at: Date(timeIntervalSince1970: 1_111_111_109)), "081804")
    }

    func testSecondsRemainingCountsDownWithinPeriod() {
        let account = OTPAccount(label: .empty, secret: sha1Seed)
        XCTAssertEqual(account.secondsRemaining(at: Date(timeIntervalSince1970: 60)), 30)
        XCTAssertEqual(account.secondsRemaining(at: Date(timeIntervalSince1970: 89)), 1)
    }

    private func assertCodes(seed: Data, algorithm: OTPAlgorithm, expected: [TimeInterval: String]) {
        var account = OTPAccount(label: .empty, secret: seed)
        account.digits = 8
        account.algorithm = algorithm
        for (timestamp, code) in expected {
            XCTAssertEqual(account.code(at: Date(timeIntervalSince1970: timestamp)), code, "at \(timestamp)")
        }
    }
}
