#if DEBUG
import Foundation

/// `swift run PersonalTools --simulate-receipt <file.receipt.json>`: records a fixture as if the
/// relay had just delivered it, to try the Money tab without a real bank email. Debug builds only.
enum ReceiptSimulation {
    private static let flag = "--simulate-receipt"

    static func requestedFiles(in arguments: [String]) -> [URL] {
        arguments.indices.dropLast()
            .filter { arguments[$0] == flag }
            .map { URL(fileURLWithPath: arguments[$0 + 1]) }
    }

    @MainActor
    static func deliver(_ files: [URL], to ledger: TransactionLedger) {
        for file in files {
            do {
                var receipt = try JSONDecoder().decode(SealedReceipt.self, from: Data(contentsOf: file))
                receipt.receivedAt = Date().timeIntervalSince1970 * 1000
                let isNew = try ledger.record(receipt, deliveryID: "simulated-\(UUID().uuidString)")
                NSLog("Simulated receipt \(file.lastPathComponent): \(isNew ? "recorded" : "already stored")")
            } catch {
                NSLog("Simulated receipt \(file.lastPathComponent) failed: \(error.localizedDescription)")
            }
        }
    }
}
#endif
