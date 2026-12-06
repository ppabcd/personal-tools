import CryptoKit
import Foundation

enum BackupError: LocalizedError, Equatable {
    case invalidRecoveryKey
    case encryptionFailed
    case unrecognizedFormat
    case wrongKeyOrDamaged
    case notConfigured
    case noBackupFound

    var errorDescription: String? {
        switch self {
        case .invalidRecoveryKey: "That recovery key isn't complete. It has 13 groups of 4 characters."
        case .encryptionFailed: "Couldn't encrypt the backup."
        case .unrecognizedFormat: "That file isn't a Personal Tools backup."
        case .wrongKeyOrDamaged: "Couldn't decrypt the backup: wrong recovery key, or the file is damaged."
        case .notConfigured: "R2 backup isn't set up yet."
        case .noBackupFound: "No backup found in that bucket."
        }
    }
}

/// The 256-bit key every backup is sealed with. Shown to the owner once as the recovery key.
struct BackupKey {
    private static let byteCount = 32
    private static let groupLength = 4

    let symmetricKey: SymmetricKey

    static func generate() -> BackupKey {
        BackupKey(symmetricKey: SymmetricKey(size: .bits256))
    }

    init(symmetricKey: SymmetricKey) {
        self.symmetricKey = symmetricKey
    }

    init(rawBytes: Data) throws {
        guard rawBytes.count == Self.byteCount else { throw BackupError.invalidRecoveryKey }
        symmetricKey = SymmetricKey(data: rawBytes)
    }

    init(recoveryText: String) throws {
        guard let bytes = Base32.decode(recoveryText) else { throw BackupError.invalidRecoveryKey }
        try self.init(rawBytes: bytes)
    }

    var rawBytes: Data {
        symmetricKey.withUnsafeBytes { Data($0) }
    }

    /// Base32 in dash-separated groups of four, e.g. `ABCD-EFGH-…`, easy to read out and type back.
    var recoveryText: String {
        let symbols = Array(Base32.encode(rawBytes))
        let groups = stride(from: 0, to: symbols.count, by: Self.groupLength).map { start in
            String(symbols[start..<min(start + Self.groupLength, symbols.count)])
        }
        return groups.joined(separator: "-")
    }
}
