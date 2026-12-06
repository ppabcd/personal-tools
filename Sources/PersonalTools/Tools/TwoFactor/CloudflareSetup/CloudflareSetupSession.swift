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
        isActive = true
    }

    func end() {
        isActive = false
        choices = CloudflareSetupChoices()
        backToForm()
        recoveryKey = nil
    }

    func backToForm() {
        plannedSteps = []
        currentStep = nil
        failure = nil
    }

    func forgetToken() {
        choices.apiToken = ""
    }

    func setUpChosenFeatures() async {
        do {
            failure = nil
            let setup = try choices.validated()
            forgetToken()
            plannedSteps = CloudflareSetupStep.allCases.filter {
                $0.isBackup ? setup.backupBucket != nil : setup.emailCodes != nil
            }
            try await setUpEmailCodes(setup)
            try await setUpBackup(setup)
            if recoveryKey == nil { end() }
        } catch {
            failure = error
        }
    }

    private func setUpEmailCodes(_ setup: ValidatedCloudflareSetup) async throws {
        guard let request = setup.emailCodes else { return }
        let provisioner = EmailRelayProvisioner(apiToken: setup.apiToken, modules: try BundledWorker.modules())
        try feed.adopt(try await provisioner.provision(request) { self.currentStep = $0 })
        // Done: a retry after a later backup failure shouldn't redo it.
        choices.includesEmailCodes = false
        _ = await feed.requestNotificationPermission()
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
