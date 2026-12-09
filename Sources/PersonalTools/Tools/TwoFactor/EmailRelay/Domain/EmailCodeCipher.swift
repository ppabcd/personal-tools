import Compression
import CryptoKit
import Foundation

/// Opens what the Worker's `sealForRecipient` sealed: X25519 with the sender's ephemeral key,
/// HKDF-SHA256 (salt = ephemeral key + our key), then AES-256-GCM. Both sides must stay in step.
///   v1: the Worker had already found the code; the plaintext is EmailCodeContents as JSON.
///   v2: the plaintext is a deflated SealedMail (the whole email), read here on the Mac.
enum EmailCodeCipher {
    private static let contexts = [
        1: Data("personal-tools email-otp v1".utf8),
        2: Data("personal-tools email-otp v2".utf8),
    ]
    /// The Worker seals at most 256 KB of email as JSON, where a control byte can grow to six
    /// (`\u0001`); anything inflating past this isn't from it.
    private static let maximumInflatedBytes = 2 * 1024 * 1024

    static func open(_ envelope: SealedEnvelope, with privateKey: Curve25519.KeyAgreement.PrivateKey) throws -> EmailCodeContents {
        guard let context = contexts[envelope.version] else { throw EmailRelayError.malformedDelivery }
        let plaintext = try plaintext(of: envelope, context: context, privateKey: privateKey)
        guard envelope.version == 2 else { return try JSONDecoder().decode(EmailCodeContents.self, from: plaintext) }
        let mail = try JSONDecoder().decode(SealedMail.self, from: try inflate(plaintext))
        return EmailCodeContents(reading: mail)
    }

    /// The decrypted bytes of any envelope sealed under `context` (each envelope version has its own).
    static func plaintext(
        of envelope: SealedEnvelope, context: Data, privateKey: Curve25519.KeyAgreement.PrivateKey
    ) throws -> Data {
        guard let ephemeralKey = Data(base64Encoded: envelope.ephemeralPublicKey),
              let nonce = Data(base64Encoded: envelope.nonce),
              let ciphertext = Data(base64Encoded: envelope.ciphertext)
        else { throw EmailRelayError.malformedDelivery }
        return try decrypt(SealedBytes(ephemeralKey: ephemeralKey, box: nonce + ciphertext, context: context), privateKey: privateKey)
    }

    private struct SealedBytes {
        let ephemeralKey: Data
        let box: Data
        let context: Data
    }

    private static func decrypt(_ sealed: SealedBytes, privateKey: Curve25519.KeyAgreement.PrivateKey) throws -> Data {
        do {
            let senderKey = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: sealed.ephemeralKey)
            let sharedSecret = try privateKey.sharedSecretFromKeyAgreement(with: senderKey)
            let messageKey = sharedSecret.hkdfDerivedSymmetricKey(
                using: SHA256.self,
                salt: sealed.ephemeralKey + privateKey.publicKey.rawRepresentation,
                sharedInfo: sealed.context,
                outputByteCount: 32
            )
            return try AES.GCM.open(AES.GCM.SealedBox(combined: sealed.box), using: messageKey, authenticating: sealed.context)
        } catch {
            throw EmailRelayError.unreadableDelivery
        }
    }

    /// Raw DEFLATE (what the Worker's CompressionStream("deflate-raw") writes), into a bounded buffer.
    static func inflate(_ deflated: Data) throws -> Data {
        guard !deflated.isEmpty else { throw EmailRelayError.malformedDelivery }
        var inflated = Data(count: maximumInflatedBytes)
        let written = inflated.withUnsafeMutableBytes { target in
            deflated.withUnsafeBytes { source in
                compression_decode_buffer(
                    target.bindMemory(to: UInt8.self).baseAddress!, maximumInflatedBytes,
                    source.bindMemory(to: UInt8.self).baseAddress!, deflated.count, nil, COMPRESSION_ZLIB
                )
            }
        }
        guard written > 0, written < maximumInflatedBytes else { throw EmailRelayError.malformedDelivery }
        return inflated.prefix(written)
    }
}

/// What a v2 Worker seals: the email itself, as latin1 text (one character per byte).
struct SealedMail: Decodable {
    let raw: String
    /// Set only by the Worker, which alone sees that Google itself sent this forwarding confirmation.
    let confirmation: Bool
    let receivedAt: Double
}

extension EmailCodeContents {
    init(reading sealed: SealedMail) {
        let mail = MailMessage(raw: sealed.raw)
        self.init(
            sender: MailSender.displayName(from: mail.from),
            subject: MailSender.displaySubject(mail.subject),
            code: CodeExtractor.code(in: mail),
            link: sealed.confirmation ? CodeExtractor.gmailConfirmationLink(in: mail) : nil,
            receivedAt: sealed.receivedAt
        )
    }
}
