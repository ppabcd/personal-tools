import SwiftUI

/// Pick backup, email codes or both; the token guide below asks only for what's picked.
struct CloudflareSetupForm: View {
    @Binding var choices: CloudflareSetupChoices
    let isBackupConfigured: Bool
    let isEmailCodesConfigured: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            backupSection
            emailCodesSection
            Divider()
            tokenSection
        }
        .textFieldStyle(.roundedBorder)
        .autocorrectionDisabled()
    }

    private var backupSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("2FA backup to R2", isOn: $choices.includesBackup)
                .disabled(isBackupConfigured)
            if isBackupConfigured {
                note("Already set up on this Mac.")
            } else if choices.includesBackup {
                note("Encrypted on this Mac first: Cloudflare only ever stores unreadable data.")
                labeled("Bucket name") { TextField(R2BackupGuide.suggestedBucket, text: $choices.bucket) }
            }
        }
    }

    private var emailCodesSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Email codes", isOn: $choices.includesEmailCodes)
            if isEmailCodesConfigured {
                note("Already set up: running it again replaces this Mac's relay key.")
            }
            if choices.includesEmailCodes {
                note("OTP emails forwarded from Gmail show up here. Needs a domain on Cloudflare.")
                emailCodesFields
            }
        }
    }

    private var emailCodesFields: some View {
        VStack(alignment: .leading, spacing: 6) {
            labeled("Your domain on Cloudflare") { TextField("example.com", text: $choices.emailCodes.domain) }
            labeled("Relay address") {
                HStack(spacing: 2) {
                    TextField("otp", text: $choices.emailCodes.mailboxName).frame(width: 90)
                    Text("@\(choices.emailCodes.domain.isEmpty ? "example.com" : choices.emailCodes.domain)")
                        .foregroundStyle(.secondary).lineLimit(1)
                }
            }
            labeled("Only accept mail forwarded from (change any time later)") {
                SenderListEditor(addresses: choices.emailCodes.allowedSenders, isDisabled: false) {
                    choices.emailCodes.allowedSenders = $0
                }
            }
        }
        .padding(.leading, 18)
    }

    private var tokenSection: some View {
        labeled("Cloudflare API token") {
            VStack(alignment: .leading, spacing: 4) {
                SecureField("Used once for setup, never saved", text: $choices.apiToken)
                if choices.includesBackup || choices.includesEmailCodes {
                    SetupGuideView(guide: CloudflareTokenGuide.guide(for: choices.scope))
                }
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func labeled(_ title: String, @ViewBuilder field: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            field()
        }
    }
}
