import Foundation

/// Like the 2FA accounts, entries are held in memory only while the Secrets tab is unlocked and on screen.
@MainActor
final class SecretStore: ObservableObject {
    @Published private(set) var entries: [SecretEntry] = []
    @Published private(set) var loadState = AccountStore.LoadState.notLoaded

    private let vault: SecretVault
    private let onSaved: () -> Void

    init(vault: SecretVault, onSaved: @escaping () -> Void) {
        self.vault = vault
        self.onSaved = onSaved
    }

    var loadError: String? {
        guard case .failed(let message) = loadState else { return nil }
        return message
    }

    func reload() {
        do {
            entries = try vault.loadEntries()
            loadState = .loaded
        } catch {
            entries = []
            loadState = .failed(error.localizedDescription)
        }
    }

    func forget() {
        entries = []
        loadState = .notLoaded
    }

    func contains(_ entry: SecretEntry) -> Bool {
        entries.contains { $0.id == entry.id }
    }

    /// Adds the entry, or replaces the one it was edited from.
    func save(_ entry: SecretEntry) throws {
        guard contains(entry) else { return try commit(entries + [entry]) }
        try commit(entries.map { $0.id == entry.id ? entry : $0 })
    }

    /// Saves only the codes, so unsaved edits to the entry's other fields stay unsaved.
    func setBackupCodes(_ codes: [BackupCode], for entryID: SecretEntry.ID) throws {
        try commit(entries.map { entry in
            guard entry.id == entryID else { return entry }
            var changed = entry
            changed.backupCodes = codes
            return changed
        })
    }

    func delete(_ entry: SecretEntry) throws {
        try commit(entries.filter { $0.id != entry.id })
    }

    /// Reads the Keychain itself, since a backup is restored while the Secrets tab isn't open.
    /// Returns how many entries were added.
    func restore(_ backedUp: [SecretEntry]) throws -> Int {
        let current = try vault.loadEntries()
        let merged = current.merging(backedUp)
        guard merged != current else { return 0 }
        try vault.saveEntries(merged)
        if loadState == .loaded { entries = merged }
        onSaved()
        return merged.count - current.count
    }

    /// Refusing writes unless loaded is what keeps a failed or skipped read from wiping the Keychain.
    private func commit(_ updatedEntries: [SecretEntry]) throws {
        guard loadState == .loaded else { throw WritesBlockedError() }
        try vault.saveEntries(updatedEntries)
        entries = updatedEntries
        onSaved()
    }
}
