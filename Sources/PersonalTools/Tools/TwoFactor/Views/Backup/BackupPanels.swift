import SwiftUI

extension BackupService.Status {
    var symbol: String {
        switch self {
        case .notConfigured: "icloud.slash"
        case .idle: "checkmark.icloud"
        case .backingUp: "arrow.triangle.2.circlepath.icloud"
        case .failed: "exclamationmark.icloud"
        }
    }

    var tint: Color {
        switch self {
        case .notConfigured: .secondary
        case .idle: .green
        case .backingUp: .accentColor
        case .failed: .red
        }
    }
}

struct BackupStatusPanel: View {
    struct Actions {
        let backUpNow: () -> Void
        let restoreLatest: () -> Void
        let verifyRecoveryKey: () -> Void
        let showRecoveryKey: () -> Void
        let disconnect: () -> Void
    }

    let status: BackupService.Status
    let lastBackupAt: Date?
    let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            summary
            if case .failed(let message) = status {
                ErrorBanner(message: message)
            }
            Button("Back Up Now", action: actions.backUpNow)
                .disabled(status == .backingUp)
            Button("Restore Latest Backup", action: actions.restoreLatest)
                .help("Adds accounts and secrets from the newest backup. Those already here are kept.")
            Button("Test Recovery Key…", action: actions.verifyRecoveryKey)
                .help("Type the key from your notes to prove it opens the latest backup. Nothing here changes.")
            Button("Show Recovery Key…", action: actions.showRecoveryKey)
            Spacer()
            BackupPrivacyNote()
            Button("Disconnect R2", role: .destructive, action: actions.disconnect)
                .help("Forgets the R2 token on this Mac. Backups and the recovery key keep working.")
        }
    }

    private var summary: some View {
        HStack(spacing: 10) {
            Image(systemName: status.symbol)
                .font(.title2)
                .foregroundStyle(status.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(status == .backingUp ? "Backing up…" : "Backs up automatically after every change")
                    .fontWeight(.semibold)
                lastBackupText
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var lastBackupText: Text {
        guard let lastBackupAt else { return Text("No backup yet") }
        return Text("Last backup \(lastBackupAt, format: .relative(presentation: .named))")
    }
}

struct BackupIntroPanel: View {
    let onSetUp: () -> Void
    let onSetUpManually: () -> Void
    let onRestore: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "lock.icloud")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("Back up your 2FA accounts and secrets to your own Cloudflare R2 bucket.")
                .fontWeight(.semibold)
            BackupPrivacyNote()
            Button(action: onSetUp) {
                Text("Set Up with Cloudflare…").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .help("One Cloudflare API token: the app makes the bucket and a key limited to it.")
            Button("Enter R2 Keys Manually…", action: onSetUpManually)
            Button("Restore from a Backup…", action: onRestore)
                .help("On a new Mac: bring your accounts and secrets back with the recovery key.")
            Spacer()
        }
    }
}

struct BackupPrivacyNote: View {
    var body: some View {
        Text("Encrypted on this Mac with AES-256-GCM before upload. R2 only ever stores ciphertext; "
            + "without your recovery key nobody, Cloudflare included, can read it.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
