import Foundation

/// What a Worker deploy carries besides its keys: the seeds of both sender lists and the address
/// whose mail takes the transaction route.
struct RelayWorkerSettings: Equatable {
    var allowedSenders: [String]
    var transactionSenders: [String]
    var transactionAddress: String?

    /// The relay's current lists, so a redeploy keeps the edits made since the last one. A Worker
    /// from before the transaction route has no transaction list yet: that reads as empty.
    static func current(for config: EmailRelayConfig) async throws -> RelayWorkerSettings {
        let allowedSenders = try await RelaySenders(config: config).current()
        let transactionSenders = (try? await RelaySenders(config: config, path: RelaySenders.transactionSendersPath).current()) ?? []
        return RelayWorkerSettings(
            allowedSenders: allowedSenders,
            transactionSenders: transactionSenders,
            transactionAddress: config.plannedTransactionAddress
        )
    }
}
