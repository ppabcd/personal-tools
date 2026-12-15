import Foundation

/// Everything one backup holds.
struct BackupContents: Equatable {
    var accounts: [OTPAccount] = []
    var secretEntries: [SecretEntry] = []

    /// Read at upload time, so each backup is complete whichever tab caused it. A failed read fails
    /// the backup: one with a part missing must never become the newest.
    @MainActor
    static func readFromKeychain() throws -> BackupContents {
        BackupContents(
            accounts: try KeychainAccountVault().loadAccounts(),
            secretEntries: try KeychainSecretVault().loadEntries()
        )
    }
}

extension BackupRoute {
    static let keychainToR2 = BackupRoute(
        readContents: BackupContents.readFromKeychain,
        makeStorage: { R2Client(credentials: $0) }
    )
}
