import XCTest
@testable import PersonalTools

final class DevToolboxTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_765_000_000)
    // {"alg":"HS256","typ":"JWT"} . {"sub":"42","name":"Alex","exp":1765003600}
    private let token = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9."
        + "eyJzdWIiOiI0MiIsIm5hbWUiOiJBbGV4IiwiZXhwIjoxNzY1MDAzNjAwfQ.c2lnbmF0dXJl"

    func testDetectsWhatWasPasted() {
        XCTAssertEqual(DevTool.detected(in: token), .jwt)
        XCTAssertEqual(DevTool.detected(in: #" {"a":1}"#), .json)
        XCTAssertEqual(DevTool.detected(in: "1765000000"), .timestamp)
        XCTAssertEqual(DevTool.detected(in: "1765000000123"), .timestamp)
        XCTAssertEqual(DevTool.detected(in: "2026-12-06T10:00:00Z"), .timestamp)
        XCTAssertEqual(DevTool.detected(in: "a%20b"), .url)
        XCTAssertEqual(DevTool.detected(in: "SGVsbG8gd29ybGQ="), .base64)
        XCTAssertEqual(DevTool.detected(in: "hello world"), .hash)
    }

    func testJWTClaimsAndExpiry() throws {
        let outputs = try DevTool.jwt.outputs(for: token, now: now)
        let payload = try XCTUnwrap(outputs.first { $0.label == "Payload" }).value
        XCTAssertTrue(payload.contains(#""name": "Alex""#))
        XCTAssertTrue(try XCTUnwrap(outputs.first { $0.label == "Expires" }).value.contains("2025-12-06T06:46:40Z"))
        XCTAssertTrue(outputs.last?.value.contains("Not verified") == true)
        XCTAssertThrowsError(try DevTool.jwt.outputs(for: "abc", now: now))
    }

    func testJSONKeepsKeyOrderAndStrings() throws {
        let outputs = try DevTool.json.outputs(for: #"{"z":1,"a":{"s":"x, {y}: \"q\""},"l":[1,2]}"#)
        XCTAssertEqual(outputs[0].value, """
        {
          "z": 1,
          "a": {
            "s": "x, {y}: \\"q\\""
          },
          "l": [
            1,
            2
          ]
        }
        """)
        XCTAssertEqual(outputs[1].value, #"{"z":1,"a":{"s":"x, {y}: \"q\""},"l":[1,2]}"#)
        XCTAssertThrowsError(try DevTool.json.outputs(for: "{bad"))
    }

    func testBase64BothWays() throws {
        let decoded = try DevTool.base64.outputs(for: "SGVsbG8gd29ybGQ")
        XCTAssertEqual(decoded.first?.value, "Hello world")
        let encoded = try DevTool.base64.outputs(for: "hi?>")
        XCTAssertEqual(encoded.first { $0.label == "Encoded" }?.value, "aGk/Pg==")
        XCTAssertEqual(encoded.first { $0.label == "Encoded (URL-safe)" }?.value, "aGk_Pg")
    }

    func testURLDecodingAndQuery() throws {
        let outputs = try DevTool.url.outputs(for: "https://x.test/?q=a%20b&lang=id")
        XCTAssertEqual(outputs[0].value, "https://x.test/?q=a b&lang=id")
        XCTAssertEqual(outputs.last?.value, "q = a b\nlang = id")
    }

    func testTimestampSecondsAndMilliseconds() throws {
        let fromSeconds = try DevTool.timestamp.outputs(for: "1765000000", now: now)
        let fromMilliseconds = try DevTool.timestamp.outputs(for: "1765000000000", now: now)
        XCTAssertEqual(fromSeconds[2].value, "2025-12-06T05:46:40Z")
        XCTAssertEqual(fromSeconds[2], fromMilliseconds[2])
        XCTAssertEqual(try DevTool.timestamp.outputs(for: "2025-12-06T05:46:40Z", now: now)[0].value, "1765000000")
    }

    func testHashesAndUUIDs() throws {
        let hashes = try DevTool.hash.outputs(for: "abc")
        XCTAssertEqual(hashes[0].value, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(hashes[3].value, "900150983cd24fb0d6963f7d28e17f72")
        let uuids = try DevTool.uuid.outputs(for: "3")
        XCTAssertEqual(uuids[0].value.split(separator: "\n").count, 3)
        XCTAssertThrowsError(try DevTool.uuid.outputs(for: "0"))
    }

    func testULIDEncodingMatchesTheSpec() throws {
        // The spec README's ULID; its time part checked independently (Crockford Base32 in Python).
        XCTAssertEqual(try ULIDTransform.timestamp(of: "01ARZ3NDEKTSV4RRFFQ69G5FAV"), 1_469_922_850_259)
        let encoded = ULIDTransform.encoded(milliseconds: 1_469_922_850_259, randomness: Array(repeating: 0, count: 10))
        XCTAssertEqual(encoded, "01ARZ3NDEK0000000000000000")
        let maximumRandomness = ULIDTransform.encoded(milliseconds: 0, randomness: Array(repeating: 0xFF, count: 10))
        XCTAssertEqual(maximumRandomness, "0000000000ZZZZZZZZZZZZZZZZ")
        XCTAssertEqual(DevTool.detected(in: "01ARZ3NDEKTSV4RRFFQ69G5FAV"), .ulid)
    }

    func testGeneratedULIDsCarryTheCurrentTimeAndAreUnique() throws {
        let made = try DevTool.ulid.outputs(for: "5", now: now)[0].value.split(separator: "\n").map(String.init)
        XCTAssertEqual(Set(made).count, 5)
        XCTAssertTrue(made.allSatisfy(ULIDTransform.looksLikeULID))
        XCTAssertEqual(try ULIDTransform.timestamp(of: made[0]), 1_765_000_000_000)
        let read = try DevTool.ulid.outputs(for: made[0], now: now)
        XCTAssertTrue(read[0].value.hasPrefix("2025-12-06T05:46:40Z"))
    }
}
