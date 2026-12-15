import CryptoKit
import Foundation

/// Backup file format: the "PTBK1" marker, then an AES-256-GCM sealed box (nonce + ciphertext + tag).
/// The marker is authenticated too, so a file can't be relabelled as another format version.
enum BackupCipher {
    private static let header = Data("PTBK1".utf8)

    struct Payload: Codable {
        let createdAt: Date
        let accounts: [OTPAccount]
        /// Missing from backups made before the Secrets tab existed.
        let secretEntries: [SecretEntry]?

        var contents: BackupContents {
            BackupContents(accounts: accounts, secretEntries: secretEntries ?? [])
        }
    }

    static func seal(_ contents: BackupContents, with key: BackupKey, at date: Date) throws -> Data {
        let payload = Payload(createdAt: date, accounts: contents.accounts, secretEntries: contents.secretEntries)
        let plaintext = try JSONEncoder().encode(payload)
        let sealedBox = try AES.GCM.seal(plaintext, using: key.symmetricKey, authenticating: header)
        guard let combined = sealedBox.combined else { throw BackupError.encryptionFailed }
        return header + combined
    }

    static func open(_ blob: Data, with key: BackupKey) throws -> Payload {
        guard blob.starts(with: header) else { throw BackupError.unrecognizedFormat }
        let plaintext = try decrypt(Data(blob.dropFirst(header.count)), with: key)
        return try JSONDecoder().decode(Payload.self, from: plaintext)
    }

    private static func decrypt(_ combined: Data, with key: BackupKey) throws -> Data {
        do {
            let sealedBox = try AES.GCM.SealedBox(combined: combined)
            return try AES.GCM.open(sealedBox, using: key.symmetricKey, authenticating: header)
        } catch {
            throw BackupError.wrongKeyOrDamaged
        }
    }
}
