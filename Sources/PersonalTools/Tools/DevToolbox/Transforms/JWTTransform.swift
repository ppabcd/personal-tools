import Foundation

/// Reads a JWT's header and claims. It does NOT verify the signature: that needs the issuer's key.
enum JWTTransform {
    private static let timeClaims = ["exp": "Expires", "iat": "Issued", "nbf": "Not before"]

    static func decode(_ input: String, now: Date) throws -> [DevOutput] {
        let parts = input.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { throw DevToolError(message: "A JWT has three parts separated by dots.") }
        let header = try JSONTransform.pretty(EncodingTransforms.base64URLBytes(String(parts[0])))
        let payloadBytes = try EncodingTransforms.base64URLBytes(String(parts[1]))
        var outputs = [
            DevOutput(label: "Header", value: header, isMultiline: true),
            DevOutput(label: "Payload", value: try JSONTransform.pretty(payloadBytes), isMultiline: true),
        ]
        outputs += try timeClaimOutputs(in: payloadBytes, now: now)
        outputs.append(DevOutput(label: "Signature", value: "Not verified: checking it needs the issuer's key."))
        return outputs
    }

    private static func timeClaimOutputs(in payload: Data, now: Date) throws -> [DevOutput] {
        guard let claims = try JSONSerialization.jsonObject(with: payload) as? [String: Any] else { return [] }
        return timeClaims.keys.sorted().compactMap { claim in
            guard let seconds = (claims[claim] as? NSNumber)?.doubleValue, let label = timeClaims[claim] else { return nil }
            let date = Date(timeIntervalSince1970: seconds)
            return DevOutput(label: label, value: TimestampTransform.describe(date, relativeTo: now))
        }
    }
}
