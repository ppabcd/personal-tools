import XCTest
@testable import PersonalTools

@MainActor
final class AccountStoreTests: XCTestCase {
    private let secret = Data([1, 2, 3, 4, 5])

    func testWritesAreRefusedBeforeLoading() {
        let vault = InMemoryVault()
        let store = AccountStore(vault: vault)
        XCTAssertThrowsError(try store.add([OTPAccount(label: .empty, secret: secret)]))
        XCTAssertNil(vault.savedAccounts)
    }

    func testFailedLoadNeverOverwritesTheVault() {
        let vault = InMemoryVault()
        vault.loadFailure = KeychainError(status: errSecAuthFailed)
        let store = AccountStore(vault: vault)
        store.reload()
        XCTAssertNotNil(store.loadError)
        XCTAssertThrowsError(try store.add([OTPAccount(label: .empty, secret: secret)]))
        XCTAssertNil(vault.savedAccounts)
    }

    func testAddSkipsDuplicateSecrets() throws {
        let store = AccountStore(vault: InMemoryVault())
        store.reload()
        let account = OTPAccount(label: AccountLabel(issuer: "A", name: ""), secret: secret)
        let outcome = try store.add([account, account])
        XCTAssertEqual(outcome, ImportOutcome(addedCount: 1, duplicateCount: 1))
        XCTAssertEqual(store.accounts.count, 1)
    }

    func testForgetDropsSecretsFromMemory() throws {
        let store = AccountStore(vault: InMemoryVault())
        store.reload()
        _ = try store.add([OTPAccount(label: .empty, secret: secret)])
        store.forget()
        XCTAssertTrue(store.accounts.isEmpty)
    }
}

private final class InMemoryVault: AccountVault {
    var savedAccounts: [OTPAccount]?
    var loadFailure: Error?

    func loadAccounts() throws -> [OTPAccount] {
        if let loadFailure { throw loadFailure }
        return savedAccounts ?? []
    }

    func saveAccounts(_ accounts: [OTPAccount]) throws {
        savedAccounts = accounts
    }
}
