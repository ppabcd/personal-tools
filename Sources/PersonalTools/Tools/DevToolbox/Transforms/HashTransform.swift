import CryptoKit
import Foundation

enum HashTransform {
    private static let maximumUUIDs = 100

    static func digests(of input: String) -> [DevOutput] {
        let bytes = Data(input.utf8)
        return [
            DevOutput(label: "SHA-256", value: hex(SHA256.hash(data: bytes))),
            DevOutput(label: "SHA-512", value: hex(SHA512.hash(data: bytes))),
            DevOutput(label: "SHA-1 (legacy)", value: hex(Insecure.SHA1.hash(data: bytes))),
            DevOutput(label: "MD5 (legacy)", value: hex(Insecure.MD5.hash(data: bytes))),
        ]
    }

    /// Random (v4) UUIDs from the system's secure generator.
    static func uuids(count input: String) throws -> [DevOutput] {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let count = text.isEmpty ? 1 : Int(text), (1...maximumUUIDs).contains(count) else {
            throw DevToolError(message: "Enter how many UUIDs, 1 to \(maximumUUIDs).")
        }
        let lowercased = (0..<count).map { _ in UUID().uuidString.lowercased() }.joined(separator: "\n")
        return [
            DevOutput(label: count == 1 ? "UUID" : "\(count) UUIDs", value: lowercased, isMultiline: count > 1),
            DevOutput(label: "Uppercase", value: lowercased.uppercased(), isMultiline: count > 1),
        ]
    }

    private static func hex(_ digest: some Digest) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}
