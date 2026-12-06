import CryptoKit
import Foundation

/// Opens what the Worker's `sealForRecipient` sealed: X25519 with the sender's ephemeral key,
/// HKDF-SHA256 (salt = ephemeral key + our key), then AES-256-GCM. Both sides must stay in step.
enum EmailCodeCipher {
    private static let supportedVersion = 1
    private static let context = Data("personal-tools email-otp v1".utf8)

    static func open(_ envelope: SealedEnvelope, with privateKey: Curve25519.KeyAgreement.PrivateKey) throws -> EmailCodeContents {
        guard envelope.version == supportedVersion,
              let ephemeralKey = Data(base64Encoded: envelope.ephemeralPublicKey),
              let nonce = Data(base64Encoded: envelope.nonce),
              let ciphertext = Data(base64Encoded: envelope.ciphertext)
        else { throw EmailRelayError.malformedDelivery }
        let plaintext = try decrypt(nonce + ciphertext, ephemeralKey: ephemeralKey, privateKey: privateKey)
        return try JSONDecoder().decode(EmailCodeContents.self, from: plaintext)
    }

    private static func decrypt(
        _ sealed: Data,
        ephemeralKey: Data,
        privateKey: Curve25519.KeyAgreement.PrivateKey
    ) throws -> Data {
        do {
            let senderKey = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: ephemeralKey)
            let sharedSecret = try privateKey.sharedSecretFromKeyAgreement(with: senderKey)
            let messageKey = sharedSecret.hkdfDerivedSymmetricKey(
                using: SHA256.self,
                salt: ephemeralKey + privateKey.publicKey.rawRepresentation,
                sharedInfo: context,
                outputByteCount: 32
            )
            return try AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: messageKey, authenticating: context)
        } catch {
            throw EmailRelayError.unreadableDelivery
        }
    }
}
