import Foundation

@MainActor
protocol AccountVault {
    func loadAccounts() throws -> [OTPAccount]
    func saveAccounts(_ accounts: [OTPAccount]) throws
}

/// All accounts live in one Keychain item, so secrets never touch a plain file on disk.
struct KeychainAccountVault: AccountVault {
    private let item = KeychainItem(service: "id.rezajuliandri.personaltools.2fa", account: "accounts")

    func loadAccounts() throws -> [OTPAccount] {
        guard let blob = try item.load() else { return [] }
        return try JSONDecoder().decode([OTPAccount].self, from: blob)
    }

    func saveAccounts(_ accounts: [OTPAccount]) throws {
        try item.save(JSONEncoder().encode(accounts))
    }
}

/// Saves through to the wrapped vault first, then hands the new list on (to the R2 backup).
struct BackingUpAccountVault: AccountVault {
    let wrapped: AccountVault
    let onSaved: @MainActor ([OTPAccount]) -> Void

    func loadAccounts() throws -> [OTPAccount] {
        try wrapped.loadAccounts()
    }

    func saveAccounts(_ accounts: [OTPAccount]) throws {
        try wrapped.saveAccounts(accounts)
        onSaved(accounts)
    }
}
