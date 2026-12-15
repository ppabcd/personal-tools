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

    func testRestoreGivesExistingAccountsTheirBackupCodes() throws {
        let store = AccountStore(vault: InMemoryVault())
        store.reload()
        var local = OTPAccount(label: AccountLabel(issuer: "Renamed", name: ""), secret: secret)
        local.backupCodes = [BackupCode(text: "aaa", isUsed: true), BackupCode(text: "bbb")]
        _ = try store.add([local])
        var backedUp = OTPAccount(label: AccountLabel(issuer: "Old", name: ""), secret: secret)
        backedUp.backupCodes = [BackupCode(text: "aaa"), BackupCode(text: "bbb", isUsed: true), BackupCode(text: "ccc")]

        let outcome = try store.restore([backedUp])

        XCTAssertEqual(outcome, ImportOutcome(addedCount: 0, duplicateCount: 1, updatedCount: 1))
        XCTAssertEqual(store.accounts.map(\.issuer), ["Renamed"])
        XCTAssertEqual(store.accounts[0].backupCodes, [
            BackupCode(text: "aaa", isUsed: true), BackupCode(text: "bbb", isUsed: true), BackupCode(text: "ccc"),
        ])
    }

    func testRestoreOntoAnEmptyMacKeepsBackupCodes() throws {
        let store = AccountStore(vault: InMemoryVault())
        store.reload()
        var backedUp = OTPAccount(label: .empty, secret: secret)
        backedUp.backupCodes = [BackupCode(text: "aaa", isUsed: true)]
        let key = BackupKey.generate()
        let blob = try BackupCipher.seal(BackupContents(accounts: [backedUp]), with: key, at: Date())
        _ = try store.restore(try BackupCipher.open(blob, with: key).accounts)
        XCTAssertEqual(store.accounts, [backedUp])
    }

    func testAccountsSavedBeforeBackupCodesStillLoad() throws {
        let encoded = try JSONEncoder().encode(OTPAccount(label: .empty, secret: secret))
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        fields["backupCodes"] = nil
        let older = try JSONSerialization.data(withJSONObject: fields)
        XCTAssertEqual(try JSONDecoder().decode(OTPAccount.self, from: older).backupCodes, [])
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
