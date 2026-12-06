import SwiftUI

/// One Cloudflare API token (kept for a day only if the owner asks) sets up the R2 backup, email codes, or both.
/// All state lives in CloudflareSetupSession, so closing the popover to use the browser loses nothing.
struct CloudflareSetupView: View {
    @EnvironmentObject private var session: CloudflareSetupSession
    @EnvironmentObject private var feed: EmailCodeFeed
    @EnvironmentObject private var backup: BackupService
    @EnvironmentObject private var popoverController: PopoverController
    @EnvironmentObject private var appLock: AppLock

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let recoveryKey = session.recoveryKey {
                    RecoveryKeyView(key: recoveryKey, onDone: session.end)
                } else {
                    header
                    session.plannedSteps.isEmpty ? AnyView(form) : AnyView(progress)
                    failureLine
                }
            }
            .padding(12)
        }
        // The token is the one thing not kept while the popover is closed.
        .onDisappear(perform: session.forgetToken)
    }

    private var header: some View {
        HStack {
            Text("Set Up with Cloudflare").font(.headline)
            Spacer()
            Button("Cancel", action: session.end)
                .keyboardShortcut(.cancelAction)
                .disabled(session.isRunning)
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("You can close this to create the token in your browser: everything except the token "
                 + "stays here until you come back.")
                .font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            CloudflareSetupForm(
                choices: $session.choices,
                isBackupConfigured: backup.isConfigured,
                isEmailCodesConfigured: feed.state != .notConfigured
            )
            HStack {
                if session.choices.keptTokenExpiresAt != nil {
                    Button("Forget Kept Token", action: session.forgetKeptToken).controlSize(.small)
                }
                Spacer()
                Button("Set Up", action: startSetup)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!session.choices.includesBackup && !session.choices.includesEmailCodes)
            }
        }
    }

    private var progress: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(session.plannedSteps) { step in
                HStack(spacing: 6) {
                    stepSymbol(for: step).frame(width: 14)
                    Text(step.title).foregroundStyle(isPending(step) ? .secondary : .primary)
                }
                .font(.callout)
            }
            if session.failure != nil {
                Button("Back to Form", action: session.backToForm)
            }
        }
    }

    @ViewBuilder
    private func stepSymbol(for step: CloudflareSetupStep) -> some View {
        if step.rawValue < (session.currentStep?.rawValue ?? -1) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        } else if step == session.currentStep, session.failure == nil {
            ProgressView().controlSize(.mini)
        } else if step == session.currentStep {
            Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
        } else {
            Image(systemName: "circle").foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder
    private var failureLine: some View {
        if let failure = session.failure {
            ErrorBanner(message: failure.localizedDescription)
            if let routing = failure as? EmailRoutingDisabledError, let url = routing.dashboardURL {
                Link("Open Email Routing in Cloudflare", destination: url).font(.caption)
            }
        }
    }

    private func isPending(_ step: CloudflareSetupStep) -> Bool {
        step.rawValue > (session.currentStep?.rawValue ?? -1)
    }

    /// Setting up a backup again reuses (and shows) the existing recovery key and moves later
    /// backups to the new bucket; starting email codes over replaces the relay key. Both ask for
    /// the owner the way Show Recovery Key does.
    private func startSetup() {
        let replacesRelay = session.choices.includesEmailCodes && session.choices.startsEmailCodesOver
            && feed.state != .notConfigured
        let needsOwner = replacesRelay || (session.choices.includesBackup && backup.holdsBackupKeyOrConnection)
        Task {
            await popoverController.keepOpen(whileAwaiting: {
                if needsOwner, !(await appLock.confirmOwner(reason: "change your backup or email relay setup")) { return }
                await session.setUpChosenFeatures()
            })
        }
    }
}
