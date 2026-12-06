import SwiftUI

struct R2CredentialFields: View {
    @Binding var credentials: R2Credentials

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Account ID", text: $credentials.accountID)
            TextField("Bucket name", text: $credentials.bucket)
            TextField("Access Key ID", text: $credentials.accessKeyID)
            SecureField("Secret Access Key", text: $credentials.secretAccessKey)
        }
        .textFieldStyle(.roundedBorder)
        .autocorrectionDisabled()
    }
}

struct SetUpBackupForm: View {
    let isWorking: Bool
    let onSubmit: (R2Credentials) -> Void

    @State private var credentials = R2Credentials()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SetupGuideView(guide: R2BackupGuide.guide(bucket: credentials.bucket, isRestoring: false))
            R2CredentialFields(credentials: $credentials)
            Text("Stored in your Keychain. A first backup is uploaded to check the token.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
            Spacer()
            HStack {
                Spacer()
                Button("Connect & Back Up") { onSubmit(credentials) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isWorking)
            }
        }
    }
}

struct RestoreBackupForm: View {
    struct Submission {
        let credentials: R2Credentials
        let recoveryText: String
    }

    let isWorking: Bool
    let onSubmit: (Submission) -> Void

    @State private var credentials = R2Credentials()
    @State private var recoveryText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connect to the bucket that holds your backup, then enter your recovery key.")
                .font(.caption)
                .foregroundStyle(.secondary)
            SetupGuideView(guide: R2BackupGuide.guide(bucket: credentials.bucket, isRestoring: true))
            R2CredentialFields(credentials: $credentials)
            TextField("Recovery key (ABCD-EFGH-…)", text: $recoveryText, axis: .vertical)
                .lineLimit(2...3)
                .font(.system(.body, design: .monospaced))
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
            Spacer()
            HStack {
                Spacer()
                Button("Restore") { onSubmit(Submission(credentials: credentials, recoveryText: recoveryText)) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isWorking)
            }
        }
    }
}

struct VerifyRecoveryKeyForm: View {
    let isWorking: Bool
    let onSubmit: (String) -> Void

    @State private var recoveryText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Type the recovery key exactly as you saved it. The latest backup is downloaded and "
                + "opened with it, the way a new Mac would. Your accounts here aren't changed.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("ABCD-EFGH-…", text: $recoveryText, axis: .vertical)
                .lineLimit(2...4)
                .font(.system(.body, design: .monospaced))
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
            Spacer()
            HStack {
                Spacer()
                Button("Test Key") { onSubmit(recoveryText) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isWorking || recoveryText.isEmpty)
            }
        }
    }
}

struct RecoveryKeyView: View {
    private static let groupsPerLine = 4

    let key: BackupKey
    let onDone: () -> Void

    @State private var hasSavedKey = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your recovery key").fontWeight(.semibold)
            Text("Save it in a password manager or on paper. It's the only way to open your backups "
                + "on another Mac. Keep it private: with it and your bucket, someone could read your 2FA codes.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(displayLines)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            Button("Copy Recovery Key") { SensitiveClipboard.copy(key.recoveryText) }
                .help("Clears from the clipboard after 30 seconds.")
            Toggle("I've saved my recovery key", isOn: $hasSavedKey)
            Spacer()
            HStack {
                Spacer()
                Button("Done", action: onDone)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!hasSavedKey)
            }
        }
    }

    private var displayLines: String {
        let groups = key.recoveryText.split(separator: "-")
        return stride(from: 0, to: groups.count, by: Self.groupsPerLine)
            .map { groups[$0..<min($0 + Self.groupsPerLine, groups.count)].joined(separator: "-") }
            .joined(separator: "\n")
    }
}
