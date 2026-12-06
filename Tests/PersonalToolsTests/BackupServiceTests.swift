import XCTest
@testable import PersonalTools

@MainActor
final class BackupServiceTests: XCTestCase {
    private let credentials = R2Credentials(
        accountID: String(repeating: "a", count: 32), bucket: "backups", accessKeyID: "id", secretAccessKey: "secret"
    )
    private let accounts = [OTPAccount(label: AccountLabel(issuer: "GitHub", name: ""), secret: Data([9, 9]))]

    func testSetUpUploadsEncryptedBackupAndRemembersTarget() async throws {
        let storage = InMemoryStorage()
        let secrets = InMemorySecrets()
        let service = makeService(storage: storage, secrets: secrets)
        let key = try await service.setUp(with: credentials, accounts: accounts)
        XCTAssertEqual(storage.objects.count, 1)
        XCTAssertEqual(secrets.credentials, credentials)
        XCTAssertEqual(try service.recoveryKey().rawBytes, key.rawBytes)
        XCTAssertEqual(service.status, .idle)
    }

    func testFailedSetUpStoresNothing() async {
        let storage = InMemoryStorage()
        storage.failure = R2HTTPError(statusCode: 403)
        let secrets = InMemorySecrets()
        let service = makeService(storage: storage, secrets: secrets)
        await XCTAssertThrowsErrorAsync(try await service.setUp(with: credentials, accounts: accounts))
        XCTAssertNil(secrets.credentials)
        XCTAssertFalse(service.isConfigured)
    }

    func testNewMacRestoresWithRecoveryKey() async throws {
        let storage = InMemoryStorage()
        let oldMac = makeService(storage: storage, secrets: InMemorySecrets())
        let key = try await oldMac.setUp(with: credentials, accounts: accounts)
        let newMac = makeService(storage: storage, secrets: InMemorySecrets())
        let recovered = try BackupKey(recoveryText: key.recoveryText)
        let restored = try await newMac.restoreLatest(from: BackupTarget(credentials: credentials, key: recovered))
        XCTAssertEqual(restored, accounts)
        XCTAssertTrue(newMac.isConfigured)
    }

    func testRestoreWithWrongKeyFailsAndConnectsNothing() async throws {
        let storage = InMemoryStorage()
        _ = try await makeService(storage: storage, secrets: InMemorySecrets()).setUp(with: credentials, accounts: accounts)
        let secrets = InMemorySecrets()
        let newMac = makeService(storage: storage, secrets: secrets)
        let target = BackupTarget(credentials: credentials, key: BackupKey.generate())
        await XCTAssertThrowsErrorAsync(try await newMac.restoreLatest(from: target))
        XCTAssertNil(secrets.credentials)
    }

    func testSavedRecoveryKeyVerifiesAgainstLatestBackup() async throws {
        let service = makeService(storage: InMemoryStorage(), secrets: InMemorySecrets())
        let key = try await service.setUp(with: credentials, accounts: accounts)
        let typedBack = try BackupKey(recoveryText: key.recoveryText)
        let accountCount = try await service.verifyRecoveryKey(typedBack)
        XCTAssertEqual(accountCount, accounts.count)
    }

    func testMistypedRecoveryKeyFailsVerification() async throws {
        let service = makeService(storage: InMemoryStorage(), secrets: InMemorySecrets())
        let key = try await service.setUp(with: credentials, accounts: accounts)
        var mistyped = Array(key.recoveryText)
        mistyped[0] = mistyped[0] == "A" ? "B" : "A"
        let wrongKey = try BackupKey(recoveryText: String(mistyped))
        await XCTAssertThrowsErrorAsync(try await service.verifyRecoveryKey(wrongKey))
    }

    func testOnlyTheNewestTenBackupsAreKept() async throws {
        let storage = InMemoryStorage()
        let service = makeService(storage: storage, secrets: InMemorySecrets())
        _ = try await service.setUp(with: credentials, accounts: accounts)
        for _ in 0..<12 {
            try await Task.sleep(for: .milliseconds(2))
            await service.backUpNow(accounts)
        }
        XCTAssertEqual(storage.objects.count, 10)
    }

    func testDisconnectKeepsTheKey() async throws {
        let secrets = InMemorySecrets()
        let service = makeService(storage: InMemoryStorage(), secrets: secrets)
        _ = try await service.setUp(with: credentials, accounts: accounts)
        try service.disconnect()
        XCTAssertFalse(service.isConfigured)
        XCTAssertNotNil(secrets.key)
    }

    func testOldBackupRenamedAsNewestIsRefused() async throws {
        let storage = InMemoryStorage()
        let service = makeService(storage: storage, secrets: InMemorySecrets())
        _ = try await service.setUp(with: credentials, accounts: accounts)
        let oldBlob = try XCTUnwrap(storage.objects.values.first)
        storage.objects[BackupService.objectPrefix + "backup-29991231T235959999Z.ptbackup"] = oldBlob
        await XCTAssertThrowsErrorAsync(try await service.restoreLatest())
    }

    func testForeignNamesAreNeitherRestoredNorPruned() async throws {
        let storage = InMemoryStorage()
        let service = makeService(storage: storage, secrets: InMemorySecrets())
        _ = try await service.setUp(with: credentials, accounts: accounts)
        let foreignName = BackupService.objectPrefix + "zzz-notes.txt"
        storage.objects[foreignName] = Data("not a backup".utf8)
        let restored = try await service.restoreLatest()
        XCTAssertEqual(restored, accounts)
        await service.backUpNow(accounts)
        XCTAssertNotNil(storage.objects[foreignName])
    }

    func testTheNewBackupSurvivesPruning() async throws {
        let storage = InMemoryStorage()
        let service = makeService(storage: storage, secrets: InMemorySecrets())
        for year in 2990..<3000 {
            storage.objects[BackupService.objectPrefix + "backup-\(year)0101T000000000Z.ptbackup"] = Data()
        }
        _ = try await service.setUp(with: credentials, accounts: accounts)
        let ownBackups = storage.objects.keys.filter { !$0.contains("backup-29") }
        XCTAssertEqual(ownBackups.count, 1)
    }

    private func makeService(storage: InMemoryStorage, secrets: InMemorySecrets) -> BackupService {
        let preferences = UserDefaults(suiteName: "BackupServiceTests-\(UUID().uuidString)") ?? .standard
        return BackupService(secrets: secrets, makeStorage: { _ in storage }, preferences: preferences)
    }
}

private func XCTAssertThrowsErrorAsync<T>(_ expression: @autoclosure () async throws -> T) async {
    do {
        _ = try await expression()
        XCTFail("expected an error")
    } catch {}
}

private final class InMemoryStorage: BackupStorage {
    var objects: [String: Data] = [:]
    var failure: Error?

    func upload(_ blob: Data, as objectKey: String) async throws {
        if let failure { throw failure }
        objects[objectKey] = blob
    }

    func download(_ objectKey: String) async throws -> Data {
        guard let blob = objects[objectKey] else { throw R2HTTPError(statusCode: 404) }
        return blob
    }

    func objectKeys(withPrefix prefix: String) async throws -> [String] {
        objects.keys.filter { $0.hasPrefix(prefix) }
    }

    func delete(_ objectKey: String) async throws {
        objects[objectKey] = nil
    }
}

private final class InMemorySecrets: BackupSecrets {
    var key: BackupKey?
    var credentials: R2Credentials?

    func loadKey() throws -> BackupKey? { key }
    func saveKey(_ key: BackupKey) throws { self.key = key }
    func loadCredentials() throws -> R2Credentials? { credentials }
    func saveCredentials(_ credentials: R2Credentials) throws { self.credentials = credentials }
    func deleteCredentials() throws { credentials = nil }
}
