import Foundation

/// The owner's recorded transactions. Receipts can arrive any time, also while the app is locked,
/// so `record` works without the list being on screen. The list itself is kept in memory only
/// while the Transactions tab shows it (`reload` on appear, `forget` on disappear).
@MainActor
final class TransactionLedger: ObservableObject {
    @Published private(set) var entries: [LedgerEntry] = []
    @Published private(set) var loadError: String?

    private let vault: TransactionVault
    private let makeReader: () -> TransactionReader
    private var isShowing = false

    init(vault: TransactionVault, makeReader: @escaping () -> TransactionReader = { .standard() }) {
        self.vault = vault
        self.makeReader = makeReader
    }

    func reload() {
        do {
            entries = Self.newestFirst(try vault.loadEntries())
            isShowing = true
            loadError = nil
        } catch {
            entries = []
            loadError = error.localizedDescription
        }
    }

    func forget() {
        entries = []
        isShowing = false
    }

    /// Reads and stores one receipt. Returns false when it was already stored (same delivery, or the
    /// same bank reference and amount arriving again), so the caller can still acknowledge it.
    @discardableResult
    func record(_ receipt: SealedReceipt, deliveryID: String) throws -> Bool {
        var stored = try vault.loadEntries()
        let transaction = makeReader().transaction(from: VerifiedEmail(receipt: receipt))
        let entry = LedgerEntry(id: deliveryID, receipt: receipt, transaction: transaction)
        guard !stored.contains(where: { $0.id == deliveryID || $0.duplicates(entry) }) else { return false }
        stored.append(entry)
        try vault.saveEntries(stored)
        if isShowing { entries = Self.newestFirst(stored) }
        return true
    }

    /// Reads every stored receipt again, e.g. after a template was added or fixed.
    func rereadAll() throws {
        let reader = makeReader()
        let updated = try vault.loadEntries().map { entry in
            LedgerEntry(id: entry.id, receipt: entry.receipt, transaction: reader.transaction(from: VerifiedEmail(receipt: entry.receipt)))
        }
        try vault.saveEntries(updated)
        if isShowing { entries = Self.newestFirst(updated) }
    }

    func delete(_ entry: LedgerEntry) throws {
        let remaining = try vault.loadEntries().filter { $0.id != entry.id }
        try vault.saveEntries(remaining)
        if isShowing { entries = Self.newestFirst(remaining) }
    }

    private static func newestFirst(_ entries: [LedgerEntry]) -> [LedgerEntry] {
        entries.sorted { $0.sortDate > $1.sortDate }
    }
}

private extension LedgerEntry {
    var sortDate: Date {
        transaction?.occurredAt ?? Date(timeIntervalSince1970: (receipt.receivedAt ?? 0) / 1000)
    }

    /// The same receipt forwarded twice: same reading source, bank reference and amount.
    func duplicates(_ other: LedgerEntry) -> Bool {
        guard let mine = transaction, let theirs = other.transaction, let reference = mine.reference else { return false }
        return mine.source == theirs.source && reference == theirs.reference && mine.amount == theirs.amount
    }
}
