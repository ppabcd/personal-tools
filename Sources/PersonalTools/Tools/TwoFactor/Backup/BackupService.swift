import Foundation

struct BackupTarget {
    let credentials: R2Credentials
    let key: BackupKey
}

/// Keeps an encrypted copy of the accounts in R2. Everything is sealed on this Mac first:
/// R2 only ever stores ciphertext it cannot read.
@MainActor
final class BackupService: ObservableObject {
    enum Status: Equatable {
        case notConfigured
        case idle
        case backingUp
        case failed(String)
    }

    static let objectPrefix = "personal-tools/2fa/"
    private static let retainedBackupCount = 10
    private static let autoBackupDelay = Duration.seconds(2)
    private static let lastBackupPreference = "lastBackupAt"

    @Published private(set) var status = Status.notConfigured
    @Published private(set) var lastBackupAt: Date?

    private let secrets: BackupSecrets
    private let makeStorage: (R2Credentials) -> BackupStorage
    private let preferences: UserDefaults
    private var pendingBackup: Task<Void, Never>?

    init(secrets: BackupSecrets, makeStorage: @escaping (R2Credentials) -> BackupStorage, preferences: UserDefaults = .standard) {
        self.secrets = secrets
        self.makeStorage = makeStorage
        self.preferences = preferences
        lastBackupAt = preferences.object(forKey: Self.lastBackupPreference) as? Date
        status = initialStatus()
    }

    var isConfigured: Bool { status != .notConfigured }

    /// True when changing the backup setup would reveal an existing key or redirect backups.
    /// An unreadable Keychain counts as "yes", so the owner is asked rather than skipped.
    var holdsBackupKeyOrConnection: Bool {
        do {
            return try secrets.loadKey() != nil || secrets.loadCredentials() != nil
        } catch {
            return true
        }
    }

    /// Uploads a first backup before saving anything, so a typo in the token never gets stored.
    /// An existing key is reused: the owner's recovery key stays valid across reconnects.
    func setUp(with credentials: R2Credentials, accounts: [OTPAccount]) async throws -> BackupKey {
        let target = BackupTarget(credentials: credentials, key: try secrets.loadKey() ?? BackupKey.generate())
        try await upload(accounts, to: target)
        try remember(target)
        return target.key
    }

    /// Debounced so a burst of edits becomes one upload.
    func scheduleBackup(of accounts: [OTPAccount]) {
        guard isConfigured else { return }
        pendingBackup?.cancel()
        pendingBackup = Task { [weak self] in
            do {
                try await Task.sleep(for: Self.autoBackupDelay)
            } catch {
                return // cancelled by a newer edit, which schedules its own backup
            }
            await self?.backUpNow(accounts)
        }
    }

    func backUpNow(_ accounts: [OTPAccount]) async {
        do {
            status = .backingUp
            try await upload(accounts, to: try configuredTarget())
            status = .idle
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    func restoreLatest() async throws -> [OTPAccount] {
        try await downloadLatest(from: try configuredTarget())
    }

    /// Restoring onto a new Mac also connects it, so later changes keep backing up with the same key.
    func restoreLatest(from target: BackupTarget) async throws -> [OTPAccount] {
        let accounts = try await downloadLatest(from: target)
        try remember(target)
        return accounts
    }

    /// Opens the newest backup with a key typed back from the owner's notes, the way a new Mac would,
    /// without touching the accounts here. Returns how many accounts it holds.
    func verifyRecoveryKey(_ key: BackupKey) async throws -> Int {
        let credentials = try configuredTarget().credentials
        return try await downloadLatest(from: BackupTarget(credentials: credentials, key: key)).count
    }

    func recoveryKey() throws -> BackupKey {
        guard let key = try secrets.loadKey() else { throw BackupError.notConfigured }
        return key
    }

    /// Forgets the R2 token only. The key stays, so the recovery key keeps opening existing backups.
    func disconnect() throws {
        pendingBackup?.cancel()
        try secrets.deleteCredentials()
        status = .notConfigured
    }

    private func upload(_ accounts: [OTPAccount], to target: BackupTarget) async throws {
        let now = Date()
        let blob = try BackupCipher.seal(accounts, with: target.key, at: now)
        let storage = makeStorage(target.credentials)
        let uploadedKey = Self.objectKey(for: now)
        try await storage.upload(blob, as: uploadedKey)
        try await pruneOldBackups(in: storage, keeping: uploadedKey)
        recordBackup(at: now)
    }

    /// Only names this app writes count, and a backup must have been sealed at the time its name says:
    /// someone who can write to the bucket but lacks the key can't pass an old backup off as the newest.
    private func downloadLatest(from target: BackupTarget) async throws -> [OTPAccount] {
        let storage = makeStorage(target.credentials)
        let keys = try await storage.objectKeys(withPrefix: Self.objectPrefix).filter(Self.isBackupName)
        guard let latestKey = keys.max() else { throw BackupError.noBackupFound }
        let backup = try BackupCipher.open(try await storage.download(latestKey), with: target.key)
        guard Self.objectKey(for: backup.createdAt) == latestKey else { throw BackupError.wrongKeyOrDamaged }
        return backup.accounts
    }

    /// The backup just uploaded always survives, whatever other names the bucket holds.
    private func pruneOldBackups(in storage: BackupStorage, keeping uploadedKey: String) async throws {
        let keys = try await storage.objectKeys(withPrefix: Self.objectPrefix).filter(Self.isBackupName).sorted()
        for staleKey in keys.dropLast(Self.retainedBackupCount) where staleKey != uploadedKey {
            try await storage.delete(staleKey)
        }
    }

    private func configuredTarget() throws -> BackupTarget {
        guard let credentials = try secrets.loadCredentials(), let key = try secrets.loadKey() else {
            throw BackupError.notConfigured
        }
        return BackupTarget(credentials: credentials, key: key)
    }

    private func remember(_ target: BackupTarget) throws {
        try secrets.saveKey(target.key)
        try secrets.saveCredentials(target.credentials)
        status = .idle
    }

    private func recordBackup(at date: Date) {
        lastBackupAt = date
        preferences.set(date, forKey: Self.lastBackupPreference)
    }

    private func initialStatus() -> Status {
        do {
            return try secrets.loadCredentials() == nil ? .notConfigured : .idle
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private static func isBackupName(_ objectKey: String) -> Bool {
        objectKey.wholeMatch(of: backupNamePattern) != nil
    }

    private static let backupNamePattern = #/personal-tools/2fa/backup-\d{8}T\d{9}Z\.ptbackup/#

    /// Timestamped names sort chronologically, so the newest backup is simply the largest key.
    private static func objectKey(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd'T'HHmmssSSS'Z'"
        return "\(objectPrefix)backup-\(formatter.string(from: date)).ptbackup"
    }
}
