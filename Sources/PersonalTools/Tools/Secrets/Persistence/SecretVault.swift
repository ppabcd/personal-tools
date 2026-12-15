import Foundation

@MainActor
protocol SecretVault {
    func loadEntries() throws -> [SecretEntry]
    func saveEntries(_ entries: [SecretEntry]) throws
}

/// All entries live in one Keychain item, apart from the 2FA accounts.
struct KeychainSecretVault: SecretVault {
    private let item = KeychainItem(service: "id.rezajuliandri.personaltools.secrets", account: "entries")

    func loadEntries() throws -> [SecretEntry] {
        guard let blob = try item.load() else { return [] }
        return try JSONDecoder().decode([SecretEntry].self, from: blob)
    }

    func saveEntries(_ entries: [SecretEntry]) throws {
        try item.save(JSONEncoder().encode(entries))
    }
}
