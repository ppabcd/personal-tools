import XCTest
@testable import PersonalTools

@MainActor
final class BackupServiceTests: XCTestCase {
    private let credentials = R2Credentials(
        accountID: String(repeating: "a", count: 32), bucket: "backups", accessKeyID: "id", secretAccessKey: "secret"
    )
    private let contents = BackupContents(
        accounts: [OTPAccount(label: AccountLabel(issuer: "GitHub", name: ""), secret: Data([9, 9]))],
        secretEntries: [SecretEntry(title: "Bank", backupCodes: [BackupCode(text: "abc-123", isUsed: true)])]
    )

    func testSetUpUploadsEncryptedBackupAndRemembersTarget() async throws {
        let storage = InMemoryStorage()
        let secrets = InMemorySecrets()
        let service = makeService(storage: storage, secrets: secrets)
        let key = try await service.setUp(with: credentials)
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
        await XCTAssertThrowsErrorAsync(try await service.setUp(with: credentials))
        XCTAssertNil(secrets.credentials)
        XCTAssertFalse(service.isConfigured)
    }

    func testNewMacRestoresWithRecoveryKey() async throws {
        let storage = InMemoryStorage()
        let oldMac = makeService(storage: storage, secrets: InMemorySecrets())
        let key = try await oldMac.setUp(with: credentials)
        let newMac = makeService(storage: storage, secrets: InMemorySecrets())
        let recovered = try BackupKey(recoveryText: key.recoveryText)
        let restored = try await newMac.restoreLatest(from: BackupTarget(credentials: credentials, key: recovered))
        XCTAssertEqual(restored, contents)
        XCTAssertTrue(newMac.isConfigured)
    }

    func testRestoreWithWrongKeyFailsAndConnectsNothing() async throws {
        let storage = InMemoryStorage()
        _ = try await makeService(storage: storage, secrets: InMemorySecrets()).setUp(with: credentials)
        let secrets = InMemorySecrets()
        let newMac = makeService(storage: storage, secrets: secrets)
        let target = BackupTarget(credentials: credentials, key: BackupKey.generate())
        await XCTAssertThrowsErrorAsync(try await newMac.restoreLatest(from: target))
        XCTAssertNil(secrets.credentials)
    }

    func testSavedRecoveryKeyVerifiesAgainstLatestBackup() async throws {
        let service = makeService(storage: InMemoryStorage(), secrets: InMemorySecrets())
        let key = try await service.setUp(with: credentials)
        let typedBack = try BackupKey(recoveryText: key.recoveryText)
        let opened = try await service.verifyRecoveryKey(typedBack)
        XCTAssertEqual(opened, contents)
    }

    func testMistypedRecoveryKeyFailsVerification() async throws {
        let service = makeService(storage: InMemoryStorage(), secrets: InMemorySecrets())
        let key = try await service.setUp(with: credentials)
        var mistyped = Array(key.recoveryText)
        mistyped[0] = mistyped[0] == "A" ? "B" : "A"
        let wrongKey = try BackupKey(recoveryText: String(mistyped))
        await XCTAssertThrowsErrorAsync(try await service.verifyRecoveryKey(wrongKey))
    }

    func testOnlyTheNewestTenBackupsAreKept() async throws {
        let storage = InMemoryStorage()
        let service = makeService(storage: storage, secrets: InMemorySecrets())
        _ = try await service.setUp(with: credentials)
        for _ in 0..<12 {
            try await Task.sleep(for: .milliseconds(2))
            await service.backUpNow()
        }
        XCTAssertEqual(storage.objects.count, 10)
    }

    func testDisconnectKeepsTheKey() async throws {
        let secrets = InMemorySecrets()
        let service = makeService(storage: InMemoryStorage(), secrets: secrets)
        _ = try await service.setUp(with: credentials)
        try service.disconnect()
        XCTAssertFalse(service.isConfigured)
        XCTAssertNotNil(secrets.key)
    }

    func testOldBackupRenamedAsNewestIsRefused() async throws {
        let storage = InMemoryStorage()
        let service = makeService(storage: storage, secrets: InMemorySecrets())
        _ = try await service.setUp(with: credentials)
        let oldBlob = try XCTUnwrap(storage.objects.values.first)
        storage.objects[BackupService.objectPrefix + "backup-29991231T235959999Z.ptbackup"] = oldBlob
        await XCTAssertThrowsErrorAsync(try await service.restoreLatest())
    }

    func testForeignNamesAreNeitherRestoredNorPruned() async throws {
        let storage = InMemoryStorage()
        let service = makeService(storage: storage, secrets: InMemorySecrets())
        _ = try await service.setUp(with: credentials)
        let foreignName = BackupService.objectPrefix + "zzz-notes.txt"
        storage.objects[foreignName] = Data("not a backup".utf8)
        let restored = try await service.restoreLatest()
        XCTAssertEqual(restored, contents)
        await service.backUpNow()
        XCTAssertNotNil(storage.objects[foreignName])
    }

    func testTheNewBackupSurvivesPruning() async throws {
        let storage = InMemoryStorage()
        let service = makeService(storage: storage, secrets: InMemorySecrets())
        for year in 2990..<3000 {
            storage.objects[BackupService.objectPrefix + "backup-\(year)0101T000000000Z.ptbackup"] = Data()
        }
        _ = try await service.setUp(with: credentials)
        let ownBackups = storage.objects.keys.filter { !$0.contains("backup-29") }
        XCTAssertEqual(ownBackups.count, 1)
    }

    func testUnreadableContentsNeverBecomeABackup() async throws {
        let storage = InMemoryStorage()
        let route = BackupRoute(readContents: { throw KeychainError(status: errSecAuthFailed) }, makeStorage: { _ in storage })
        let service = BackupService(secrets: InMemorySecrets(), route: route, preferences: .standard)
        await XCTAssertThrowsErrorAsync(try await service.setUp(with: credentials))
        XCTAssertTrue(storage.objects.isEmpty)
    }

    private func makeService(storage: InMemoryStorage, secrets: InMemorySecrets) -> BackupService {
        let preferences = UserDefaults(suiteName: "BackupServiceTests-\(UUID().uuidString)") ?? .standard
        let route = BackupRoute(readContents: { [contents] in contents }, makeStorage: { _ in storage })
        return BackupService(secrets: secrets, route: route, preferences: preferences)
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
