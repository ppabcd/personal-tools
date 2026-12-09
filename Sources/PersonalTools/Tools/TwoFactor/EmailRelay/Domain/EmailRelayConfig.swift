import Foundation

/// Everything this Mac needs to reach its relay. Lives only in the Keychain.
struct EmailRelayConfig: Codable, Equatable {
    let workerURL: URL
    let deviceToken: String
    let privateKeyRaw: Data
    let relayAddress: String
    /// Where bank receipts go, once its routing rule exists (set up or updated with a setup token).
    var transactionAddress: String?

    /// The mailbox for bank receipts, on the relay's own domain.
    var plannedTransactionAddress: String? {
        relayAddress.split(separator: "@").last.map { "transaction@\($0)" }
    }
}

struct EmailRelayConfigVault {
    private let item = KeychainItem(service: "id.rezajuliandri.personaltools.email-relay", account: "config")

    func load() throws -> EmailRelayConfig? {
        guard let encoded = try item.load() else { return nil }
        return try JSONDecoder().decode(EmailRelayConfig.self, from: encoded)
    }

    func save(_ config: EmailRelayConfig) throws {
        try item.save(JSONEncoder().encode(config))
    }

    func delete() throws {
        try item.delete()
    }
}
