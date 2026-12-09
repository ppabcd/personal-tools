import CryptoKit
import Foundation

/// One stored receipt: what arrived, kept so it can be read again when a template improves, and
/// what was read from it (nil when no template could read it yet).
struct LedgerEntry: Codable, Equatable, Identifiable {
    /// The relay delivery's id, so a delivery that arrives twice is stored once.
    let id: String
    let receipt: SealedReceipt
    var transaction: Transaction?
}

protocol TransactionVault {
    func loadEntries() throws -> [LedgerEntry]
    func saveEntries(_ entries: [LedgerEntry]) throws
}

/// Transactions live in one file sealed with AES-256-GCM under a key that stays in the Keychain,
/// so the file alone (a backup, another account on this Mac) reveals nothing.
struct EncryptedFileTransactionVault: TransactionVault {
    private static let context = Data("personal-tools transaction ledger v1".utf8)

    let file: URL
    var keys: LedgerKeyStore = KeychainLedgerKeyStore()

    static var standardFile: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appending(path: "PersonalTools/transactions.sealed")
    }

    func loadEntries() throws -> [LedgerEntry] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        guard let key = try keys.existingKey() else { throw TransactionVaultError.keyMissing }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: file))
        let plaintext = try AES.GCM.open(box, using: key, authenticating: Self.context)
        return try JSONDecoder().decode([LedgerEntry].self, from: plaintext)
    }

    func saveEntries(_ entries: [LedgerEntry]) throws {
        let key = try keys.existingKey() ?? keys.newKey()
        let sealed = try AES.GCM.seal(JSONEncoder().encode(entries), using: key, authenticating: Self.context)
        guard let combined = sealed.combined else { throw TransactionVaultError.sealingFailed }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try combined.write(to: file, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}

protocol LedgerKeyStore {
    func existingKey() throws -> SymmetricKey?
    func newKey() throws -> SymmetricKey
}

struct KeychainLedgerKeyStore: LedgerKeyStore {
    private let item = KeychainItem(service: "id.rezajuliandri.personaltools.transactions", account: "ledger-key")

    func existingKey() throws -> SymmetricKey? {
        try item.load().map { SymmetricKey(data: $0) }
    }

    func newKey() throws -> SymmetricKey {
        let key = SymmetricKey(size: .bits256)
        try item.save(key.withUnsafeBytes { Data($0) })
        return key
    }
}

enum TransactionVaultError: LocalizedError {
    case keyMissing
    case sealingFailed

    var errorDescription: String? {
        switch self {
        case .keyMissing: "The transactions file exists but its key is gone from the Keychain."
        case .sealingFailed: "Transactions couldn't be encrypted."
        }
    }
}
