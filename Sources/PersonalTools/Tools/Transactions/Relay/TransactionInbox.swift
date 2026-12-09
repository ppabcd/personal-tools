import CryptoKit
import Foundation

/// Takes bank receipts off the relay feed: opens each one, records it in the ledger, and only then
/// tells the relay to delete its copy. Anything that fails stays on the relay (for up to seven days)
/// and comes again on the next connection.
@MainActor
final class TransactionInbox {
    private let ledger: TransactionLedger
    private let isEnabled: () -> Bool

    init(ledger: TransactionLedger, isEnabled: @escaping () -> Bool = { true }) {
        self.ledger = ledger
        self.isEnabled = isEnabled
    }

    /// With Money turned off nothing is recorded or acknowledged: the relay keeps the sealed
    /// receipt until it expires, so turning Money back on within seven days loses nothing.
    func receive(_ delivery: RelayDelivery, relay config: EmailRelayConfig) {
        guard isEnabled() else { return }
        do {
            let privateKey = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: config.privateKeyRaw)
            var receipt = try TransactionCipher.open(delivery.envelope, with: privateKey)
            receipt.receivedAt = receipt.receivedAt ?? delivery.receivedAt
            try ledger.record(receipt, deliveryID: delivery.id)
        } catch {
            NSLog("Kept a receipt on the relay: \(error.localizedDescription)")
            return
        }
        Task {
            do {
                try await RelayTransactions(config: config).acknowledge(deliveryID: delivery.id)
            } catch {
                NSLog("The relay keeps a stored receipt until it expires: \(error.localizedDescription)")
            }
        }
    }
}
