import CryptoKit
import Foundation

struct SignableRequest {
    var method: String
    var host: String
    /// Already URI-encoded, starting with "/".
    var path: String
    var query: [String: String] = [:]
    /// Extra headers to sign, with lowercase names.
    var headers: [String: String] = [:]
    var payloadHash: String
}

/// AWS Signature Version 4, which R2's S3-compatible API requires on every request.
struct S3RequestSigner {
    private static let algorithm = "AWS4-HMAC-SHA256"
    private static let unreservedCharacters = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    let accessKeyID: String
    let secretAccessKey: String
    let region: String
    var service = "s3"

    static func uriEncode(_ component: String) -> String {
        component.addingPercentEncoding(withAllowedCharacters: unreservedCharacters) ?? component
    }

    static func canonicalQuery(_ query: [String: String]) -> String {
        query.sorted { $0.key < $1.key }
            .map { "\(uriEncode($0.key))=\(uriEncode($0.value))" }
            .joined(separator: "&")
    }

    static func hexSHA256(_ bytes: Data) -> String {
        hex(Data(SHA256.hash(data: bytes)))
    }

    /// Every header the request must carry, `authorization` included.
    func signedHeaders(for request: SignableRequest, at date: Date) -> [String: String] {
        let timestamp = SigningTimestamp(date)
        let headers = request.headers.merging([
            "host": request.host,
            "x-amz-content-sha256": request.payloadHash,
            "x-amz-date": timestamp.full,
        ]) { _, required in required }
        let scope = "\(timestamp.day)/\(region)/\(service)/aws4_request"
        let canonical = canonicalRequest(request, headers: headers)
        let stringToSign = [Self.algorithm, timestamp.full, scope, Self.hexSHA256(Data(canonical.utf8))]
            .joined(separator: "\n")
        let signature = Self.hex(hmac(signingKey(day: timestamp.day), stringToSign))
        let authorization = "\(Self.algorithm) Credential=\(accessKeyID)/\(scope), "
            + "SignedHeaders=\(headers.keys.sorted().joined(separator: ";")), Signature=\(signature)"
        return headers.merging(["authorization": authorization]) { _, signed in signed }
    }

    private func canonicalRequest(_ request: SignableRequest, headers: [String: String]) -> String {
        let sortedHeaders = headers.sorted { $0.key < $1.key }
        let canonicalHeaders = sortedHeaders
            .map { "\($0.key):\($0.value.trimmingCharacters(in: .whitespaces))\n" }
            .joined()
        let signedHeaderNames = sortedHeaders.map(\.key).joined(separator: ";")
        return [
            request.method, request.path, Self.canonicalQuery(request.query),
            canonicalHeaders, signedHeaderNames, request.payloadHash,
        ].joined(separator: "\n")
    }

    private func signingKey(day: String) -> Data {
        let dateKey = hmac(Data("AWS4\(secretAccessKey)".utf8), day)
        let regionKey = hmac(dateKey, region)
        let serviceKey = hmac(regionKey, service)
        return hmac(serviceKey, "aws4_request")
    }

    private func hmac(_ key: Data, _ message: String) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: SymmetricKey(data: key)))
    }

    private static func hex(_ bytes: Data) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
}

private struct SigningTimestamp {
    let full: String
    let day: String

    init(_ date: Date) {
        full = Self.formatted(date, pattern: "yyyyMMdd'T'HHmmss'Z'")
        day = Self.formatted(date, pattern: "yyyyMMdd")
    }

    private static func formatted(_ date: Date, pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
