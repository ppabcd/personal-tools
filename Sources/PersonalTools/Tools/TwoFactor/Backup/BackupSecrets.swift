import Foundation

@MainActor
protocol BackupSecrets {
    func loadKey() throws -> BackupKey?
    func saveKey(_ key: BackupKey) throws
    func loadCredentials() throws -> R2Credentials?
    func saveCredentials(_ credentials: R2Credentials) throws
    func deleteCredentials() throws
}

/// The backup key and the R2 token live in the Keychain next to the accounts, never in a file.
struct KeychainBackupSecrets: BackupSecrets {
    private static let service = "id.rezajuliandri.personaltools.backup"

    private let keyItem = KeychainItem(service: Self.service, account: "backup-key")
    private let credentialsItem = KeychainItem(service: Self.service, account: "r2-credentials")

    func loadKey() throws -> BackupKey? {
        guard let rawBytes = try keyItem.load() else { return nil }
        return try BackupKey(rawBytes: rawBytes)
    }

    func saveKey(_ key: BackupKey) throws {
        try keyItem.save(key.rawBytes)
    }

    func loadCredentials() throws -> R2Credentials? {
        guard let encoded = try credentialsItem.load() else { return nil }
        return try JSONDecoder().decode(R2Credentials.self, from: encoded)
    }

    func saveCredentials(_ credentials: R2Credentials) throws {
        try credentialsItem.save(JSONEncoder().encode(credentials))
    }

    func deleteCredentials() throws {
        try credentialsItem.delete()
    }
}
