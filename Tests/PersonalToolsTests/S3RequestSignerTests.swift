import XCTest
@testable import PersonalTools

/// "GET Object" example from the AWS Signature Version 4 documentation for Amazon S3.
final class S3RequestSignerTests: XCTestCase {
    private let emptyPayloadHash = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"

    func testMatchesAWSDocumentedSignature() {
        let signer = S3RequestSigner(
            accessKeyID: "AKIAIOSFODNN7EXAMPLE",
            secretAccessKey: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY",
            region: "us-east-1"
        )
        let request = SignableRequest(
            method: "GET",
            host: "examplebucket.s3.amazonaws.com",
            path: "/test.txt",
            headers: ["range": "bytes=0-9"],
            payloadHash: emptyPayloadHash
        )
        let headers = signer.signedHeaders(for: request, at: Date(timeIntervalSince1970: 1_369_353_600))
        XCTAssertEqual(headers["x-amz-date"], "20130524T000000Z")
        XCTAssertEqual(
            headers["authorization"],
            "AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/us-east-1/s3/aws4_request, "
                + "SignedHeaders=host;range;x-amz-content-sha256;x-amz-date, "
                + "Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41"
        )
    }

    func testCanonicalQueryIsSortedAndEncoded() {
        let query = S3RequestSigner.canonicalQuery(["prefix": "personal-tools/2fa/", "list-type": "2"])
        XCTAssertEqual(query, "list-type=2&prefix=personal-tools%2F2fa%2F")
    }
}
