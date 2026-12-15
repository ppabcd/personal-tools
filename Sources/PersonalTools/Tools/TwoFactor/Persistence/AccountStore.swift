import Foundation

struct ImportOutcome: Equatable {
    let addedCount: Int
    let duplicateCount: Int
    /// Accounts already here that got backup codes, or "used" marks, from a restored backup.
    var updatedCount = 0
}

struct WritesBlockedError: LocalizedError {
    var errorDescription: String? { "Not saved: the saved items aren't loaded from the Keychain right now." }
}

/// Secrets are held in memory only while the 2FA screen is unlocked and on screen:
/// the view loads them on appear and calls `forget()` when it goes away.
@MainActor
final class AccountStore: ObservableObject {
    enum LoadState: Equatable {
        case notLoaded
        case loaded
        case failed(String)
    }

    @Published private(set) var accounts: [OTPAccount] = []
    @Published private(set) var loadState = LoadState.notLoaded

    private let vault: AccountVault

    init(vault: AccountVault) {
        self.vault = vault
    }

    var loadError: String? {
        guard case .failed(let message) = loadState else { return nil }
        return message
    }

    func reload() {
        do {
            accounts = try vault.loadAccounts()
            loadState = .loaded
        } catch {
            accounts = []
            loadState = .failed(error.localizedDescription)
        }
    }

    func forget() {
        accounts = []
        loadState = .notLoaded
    }

    func add(_ candidates: [OTPAccount]) throws -> ImportOutcome {
        let newAccounts = accountsNotYetStored(candidates)
        if !newAccounts.isEmpty {
            try commit(accounts + newAccounts)
        }
        return ImportOutcome(addedCount: newAccounts.count, duplicateCount: candidates.count - newAccounts.count)
    }

    /// Like `add`, but an account already here also gets the backup codes it lacks.
    func restore(_ backedUp: [OTPAccount]) throws -> ImportOutcome {
        let merged = accounts.map { mergingBackupCodes(into: $0, from: backedUp) }
        let newAccounts = accountsNotYetStored(backedUp)
        let updatedCount = zip(accounts, merged).filter { $0 != $1 }.count
        if updatedCount > 0 || !newAccounts.isEmpty {
            try commit(merged + newAccounts)
        }
        return ImportOutcome(
            addedCount: newAccounts.count,
            duplicateCount: backedUp.count - newAccounts.count,
            updatedCount: updatedCount
        )
    }

    /// Saves only the codes, so unsaved edits to the account's other fields stay unsaved.
    func setBackupCodes(_ codes: [BackupCode], for accountID: OTPAccount.ID) throws {
        try commit(accounts.map { account in
            guard account.id == accountID else { return account }
            var changed = account
            changed.backupCodes = codes
            return changed
        })
    }

    func update(_ account: OTPAccount) throws {
        try commit(accounts.map { $0.id == account.id ? account : $0 })
    }

    func delete(_ account: OTPAccount) throws {
        try commit(accounts.filter { $0.id != account.id })
    }

    func move(_ account: OTPAccount, by offset: Int) throws {
        guard let index = accounts.firstIndex(where: { $0.id == account.id }) else { return }
        let destination = index + offset
        guard accounts.indices.contains(destination) else { return }
        var reordered = accounts
        reordered.swapAt(index, destination)
        try commit(reordered)
    }

    private func mergingBackupCodes(into account: OTPAccount, from backedUp: [OTPAccount]) -> OTPAccount {
        var merged = account
        for candidate in backedUp where candidate.secret == account.secret {
            merged.backupCodes = merged.backupCodes.merging(candidate.backupCodes)
        }
        return merged
    }

    private func accountsNotYetStored(_ candidates: [OTPAccount]) -> [OTPAccount] {
        var knownSecrets = Set(accounts.map(\.secret))
        return candidates.filter { knownSecrets.insert($0.secret).inserted }
    }

    /// Refusing writes unless loaded is what keeps a failed or skipped read from wiping the Keychain.
    private func commit(_ updatedAccounts: [OTPAccount]) throws {
        guard loadState == .loaded else { throw WritesBlockedError() }
        try vault.saveAccounts(updatedAccounts)
        accounts = updatedAccounts
    }
}
