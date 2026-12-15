import XCTest
@testable import PersonalTools

@MainActor
final class SecretStoreTests: XCTestCase {
    private let bank = SecretEntry(title: "Bank", backupCodes: [BackupCode(text: "aaa"), BackupCode(text: "bbb")])

    func testSavingAddsThenReplaces() throws {
        let vault = InMemorySecretVault()
        var saveCount = 0
        let store = SecretStore(vault: vault, onSaved: { saveCount += 1 })
        store.reload()
        try store.save(bank)
        var renamed = bank
        renamed.title = "My Bank"
        try store.save(renamed)
        XCTAssertEqual(vault.entries, [renamed])
        XCTAssertEqual(saveCount, 2)
    }

    func testWritesAreRefusedUnlessLoaded() {
        let vault = InMemorySecretVault()
        vault.loadFailure = KeychainError(status: errSecAuthFailed)
        let store = SecretStore(vault: vault, onSaved: {})
        XCTAssertThrowsError(try store.save(bank))
        store.reload()
        XCTAssertNotNil(store.loadError)
        XCTAssertThrowsError(try store.save(bank))
        XCTAssertThrowsError(try store.restore([bank]))
        XCTAssertTrue(vault.entries.isEmpty)
    }

    func testRestoreWorksWhileTheTabIsClosedAndKeepsWhatIsHere() throws {
        let vault = InMemorySecretVault()
        var local = bank
        local.title = "Renamed"
        local.backupCodes[0].isUsed = true
        vault.entries = [local]
        let shop = SecretEntry(title: "Shop")
        let store = SecretStore(vault: vault, onSaved: {})
        XCTAssertEqual(try store.restore([bank, shop]), 1)
        XCTAssertEqual(vault.entries, [local, shop])
        XCTAssertTrue(store.entries.isEmpty)
    }
}

private final class InMemorySecretVault: SecretVault {
    var entries: [SecretEntry] = []
    var loadFailure: Error?

    func loadEntries() throws -> [SecretEntry] {
        if let loadFailure { throw loadFailure }
        return entries
    }

    func saveEntries(_ entries: [SecretEntry]) throws {
        self.entries = entries
    }
}
