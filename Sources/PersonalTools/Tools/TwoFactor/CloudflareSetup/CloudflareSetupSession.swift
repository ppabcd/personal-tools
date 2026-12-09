import Foundation

/// The Cloudflare setup in progress. It lives at app level, not in a view, because setting up
/// means hopping to the browser: that closes the popover, and the form must still be there after.
/// The API token is the exception: it's dropped whenever the popover closes (see CloudflareSetupView).
@MainActor
final class CloudflareSetupSession: ObservableObject {
    struct Preselection {
        var backup = false
        var emailCodes = false
    }

    @Published private(set) var isActive = false
    @Published var choices = CloudflareSetupChoices()
    @Published private(set) var plannedSteps: [CloudflareSetupStep] = []
    @Published private(set) var currentStep: CloudflareSetupStep?
    @Published private(set) var failure: Error?
    /// Shown until the owner confirms they saved it; the app lock still guards the screen.
    @Published private(set) var recoveryKey: BackupKey?

    private let keptToken = KeptCloudflareToken()
    private let feed: EmailCodeFeed
    private let backup: BackupService
    private let store: AccountStore

    init(feed: EmailCodeFeed, backup: BackupService, store: AccountStore) {
        self.feed = feed
        self.backup = backup
        self.store = store
    }

    var isRunning: Bool { !plannedSteps.isEmpty && failure == nil }

    /// Re-entering an unfinished setup keeps what was already typed.
    func begin(_ preselection: Preselection) {
        guard !isActive else { return }
        choices = CloudflareSetupChoices()
        choices.includesBackup = preselection.backup && !backup.isConfigured
        choices.includesEmailCodes = preselection.emailCodes
        choices.configuredRelayDomain = feed.relayAddress?.split(separator: "@").last.map(String.init)
        choices.keptTokenExpiresAt = keptToken.load()?.expiresAt
        isActive = true
    }

    func end() {
        isActive = false
        choices = CloudflareSetupChoices()
        backToForm()
        recoveryKey = nil
    }

    /// Called when the app locks: a recovery key still on screen goes with it (Show Recovery Key
    /// brings it back after Touch ID).
    func hideRecoveryKey() {
        guard recoveryKey != nil else { return }
        end()
    }

    func backToForm() {
        plannedSteps = []
        currentStep = nil
        failure = nil
    }

    func forgetToken() {
        choices.apiToken = ""
    }

    func forgetKeptToken() {
        keptToken.forget()
        choices.keptTokenExpiresAt = nil
    }

    func setUpChosenFeatures() async {
        do {
            failure = nil
            let setup = try tokenFilledChoices().validated()
            try keepTokenIfAsked(setup.apiToken)
            forgetToken()
            plannedSteps = CloudflareSetupStep.allCases.filter(setup.includes)
            try await setUpEmailCodes(setup)
            try await setUpBackup(setup)
            if recoveryKey == nil { end() }
        } catch {
            if Self.isRefusedToken(error) { forgetKeptToken() }
            failure = error
        }
    }

    /// A token Cloudflare refuses is no use to keep. Missing permissions or a wrong zone don't count.
    static func isRefusedToken(_ error: Error) -> Bool {
        guard let apiError = error as? CloudflareAPIError else { return false }
        let mentionsBadToken = apiError.messages.contains {
            $0.localizedCaseInsensitiveContains("invalid") && $0.localizedCaseInsensitiveContains("token")
        }
        return apiError.statusCode == 401 || mentionsBadToken
    }

    private func tokenFilledChoices() -> CloudflareSetupChoices {
        var filled = choices
        if filled.apiToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let kept = keptToken.load() {
            filled.apiToken = kept.token
        }
        return filled
    }

    private func keepTokenIfAsked(_ token: String) throws {
        guard choices.keepsToken, !choices.apiToken.isEmpty else { return }
        try keptToken.keep(token)
        choices.keptTokenExpiresAt = keptToken.load()?.expiresAt
    }

    private func setUpEmailCodes(_ setup: ValidatedCloudflareSetup) async throws {
        let modules = try BundledWorker.modules()
        let provisioner = EmailRelayProvisioner(apiToken: setup.apiToken, modules: modules)
        if setup.updatesEmailCodes {
            try await updateEmailCodes(with: provisioner)
        } else if let request = setup.emailCodes {
            try feed.adopt(try await provisioner.provision(request) { self.currentStep = $0 })
            _ = await feed.requestNotificationPermission()
        } else {
            return
        }
        RelayWorkerVersion.recordDeployed(modules)
        // Done: a retry after a later backup failure shouldn't redo it.
        choices.includesEmailCodes = false
    }

    /// The sender lists are read back from the relay, so edits made in the app since setup survive.
    /// A setup token may edit routing, so this is also what routes the transaction address of a
    /// relay set up before it existed.
    private func updateEmailCodes(with provisioner: EmailRelayProvisioner) async throws {
        guard let config = try feed.currentConfig() else { throw EmailRelaySetupError.relayNotSetUp }
        let settings = try await RelayWorkerSettings.current(for: config)
        try feed.remember(try await provisioner.update(config, settings: settings) { self.currentStep = $0 })
    }

    private func setUpBackup(_ setup: ValidatedCloudflareSetup) async throws {
        guard let bucket = setup.backupBucket else { return }
        let provisioner = R2BackupProvisioner(apiToken: setup.apiToken)
        let credentials = try await provisioner.provision(bucket: bucket) { self.currentStep = $0 }
        currentStep = .firstBackup
        recoveryKey = try await backUpCurrentAccounts(to: credentials)
    }

    /// The 2FA list may not be open (e.g. from the Email tab), so it's loaded just for this
    /// first upload and forgotten again if it wasn't loaded before.
    private func backUpCurrentAccounts(to credentials: R2Credentials) async throws -> BackupKey {
        let wasLoaded = store.loadState == .loaded
        if !wasLoaded { store.reload() }
        defer { if !wasLoaded { store.forget() } }
        guard store.loadState == .loaded else { throw WritesBlockedError() }
        return try await backup.setUp(with: credentials, accounts: store.accounts)
    }
}
