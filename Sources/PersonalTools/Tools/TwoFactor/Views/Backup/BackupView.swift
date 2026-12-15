import SwiftUI

struct BackupView: View {
    private enum Mode {
        case overview
        case setUp
        case restore
        case verifyRecoveryKey
        case recoveryKey(BackupKey)
    }

    private enum Feedback {
        case success(String)
        case failure(String)
    }

    let onClose: () -> Void

    @EnvironmentObject private var backup: BackupService
    @EnvironmentObject private var store: AccountStore
    @EnvironmentObject private var secretStore: SecretStore
    @EnvironmentObject private var appLock: AppLock
    @EnvironmentObject private var popoverController: PopoverController
    @EnvironmentObject private var cloudflareSetup: CloudflareSetupSession
    @State private var mode = Mode.overview
    @State private var isWorking = false
    @State private var feedback: Feedback?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            content
            feedbackLine
        }
        .padding(12)
    }

    private var header: some View {
        HStack {
            Text("R2 Backup").font(.headline)
            if isWorking {
                ProgressView().controlSize(.small)
            }
            Spacer()
            Button(isShowingOverview ? "Close" : "Back", action: goBack)
                .keyboardShortcut(.cancelAction)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch mode {
        case .overview where backup.isConfigured:
            BackupStatusPanel(status: backup.status, lastBackupAt: backup.lastBackupAt, actions: statusActions)
        case .overview:
            BackupIntroPanel(
                onSetUp: { cloudflareSetup.begin(.init(backup: true)) },
                onSetUpManually: { mode = .setUp },
                onRestore: { mode = .restore }
            )
        case .setUp:
            SetUpBackupForm(isWorking: isWorking, onSubmit: setUp(with:))
        case .restore:
            RestoreBackupForm(isWorking: isWorking, onSubmit: restoreOntoThisMac(from:))
        case .verifyRecoveryKey:
            VerifyRecoveryKeyForm(isWorking: isWorking, onSubmit: verifyRecoveryKey(typed:))
        case .recoveryKey(let key):
            RecoveryKeyView(key: key, onDone: { mode = .overview })
        }
    }

    @ViewBuilder
    private var feedbackLine: some View {
        switch feedback {
        case .success(let message): Text(message).font(.caption).foregroundStyle(.green)
        case .failure(let message): ErrorBanner(message: message)
        case nil: EmptyView()
        }
    }

    private var isShowingOverview: Bool {
        guard case .overview = mode else { return false }
        return true
    }

    private var statusActions: BackupStatusPanel.Actions {
        BackupStatusPanel.Actions(
            backUpNow: { Task { await backup.backUpNow() } },
            restoreLatest: restoreLatest,
            verifyRecoveryKey: { feedback = nil; mode = .verifyRecoveryKey },
            showRecoveryKey: showRecoveryKey,
            disconnect: disconnect
        )
    }

    private func goBack() {
        guard !isShowingOverview else { return onClose() }
        feedback = nil
        mode = .overview
    }

    /// Setting up again reuses and shows the existing recovery key, so it needs the owner too.
    private func setUp(with credentials: R2Credentials) {
        attempt {
            guard await confirmOwnerIfBackupExists(reason: "set up your 2FA backup again") else { return }
            let key = try await backup.setUp(with: try credentials.validated())
            mode = .recoveryKey(key)
        }
    }

    /// Restoring connects this Mac to the given bucket and key, replacing any it already has.
    private func restoreOntoThisMac(from form: RestoreBackupForm.Submission) {
        attempt {
            guard await confirmOwnerIfBackupExists(reason: "replace your 2FA backup settings") else { return }
            let target = BackupTarget(
                credentials: try form.credentials.validated(),
                key: try BackupKey(recoveryText: form.recoveryText)
            )
            try restore(try await backup.restoreLatest(from: target))
            mode = .overview
        }
    }

    private func verifyRecoveryKey(typed recoveryText: String) {
        attempt {
            let contents = try await backup.verifyRecoveryKey(try BackupKey(recoveryText: recoveryText))
            let summary = "\(contents.accounts.count) account(s), \(contents.secretEntries.count) secret(s)"
            feedback = .success("✓ Your recovery key works: it opened the latest backup (\(summary)).")
            mode = .overview
        }
    }

    private func restoreLatest() {
        attempt { try restore(try await backup.restoreLatest()) }
    }

    /// The recovery key opens every backup, so seeing it asks for the owner again.
    private func showRecoveryKey() {
        attempt {
            guard await confirmOwner(reason: "show your backup recovery key") else { return }
            mode = .recoveryKey(try backup.recoveryKey())
        }
    }

    /// Stops the backups, so it asks for the owner like the other changes to the backup.
    private func disconnect() {
        attempt {
            guard await confirmOwner(reason: "disconnect your 2FA backup") else { return }
            try backup.disconnect()
        }
    }

    private func confirmOwnerIfBackupExists(reason: String) async -> Bool {
        guard backup.holdsBackupKeyOrConnection else { return true }
        return await confirmOwner(reason: reason)
    }

    private func confirmOwner(reason: String) async -> Bool {
        await popoverController.keepOpen(whileAwaiting: { await appLock.confirmOwner(reason: reason) })
    }

    private func restore(_ contents: BackupContents) throws {
        let outcome = try store.restore(contents.accounts)
        report(outcome, addedSecretCount: try secretStore.restore(contents.secretEntries))
    }

    private func report(_ outcome: ImportOutcome, addedSecretCount: Int) {
        let skipped = outcome.duplicateCount > 0 ? ", \(outcome.duplicateCount) already here" : ""
        let updated = outcome.updatedCount > 0 ? ", backup codes updated on \(outcome.updatedCount)" : ""
        let secrets = addedSecretCount > 0 ? ", plus \(addedSecretCount) secret(s)" : ""
        feedback = .success("Restored \(outcome.addedCount) account(s)\(skipped)\(updated)\(secrets).")
    }

    private func attempt(_ work: @escaping () async throws -> Void) {
        isWorking = true
        feedback = nil
        Task {
            do {
                try await work()
            } catch {
                feedback = .failure(error.localizedDescription)
            }
            isWorking = false
        }
    }
}
