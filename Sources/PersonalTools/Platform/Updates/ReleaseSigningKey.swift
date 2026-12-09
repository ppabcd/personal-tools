import CryptoKit
import Foundation

/// The public half of the key that signs release DMGs (see tools/release_signing.swift).
/// An update is installed only if its DMG carries a valid signature from this key.
enum ReleaseSigningKey {
    private static let publicKeyBase64 = "SYS0A0Hw+Dw/EDoCxYR5RCBoCsKE2ajV9kn802nxw6E="

    static func isValidSignature(_ signatureText: String, of signedBytes: Data) -> Bool {
        guard let keyBytes = Data(base64Encoded: publicKeyBase64),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyBytes),
              let signature = Data(base64Encoded: signatureText.trimmingCharacters(in: .whitespacesAndNewlines))
        else { return false }
        return key.isValidSignature(signature, for: signedBytes)
    }
}
