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
            Toggle(choices.configuredRelayDomain == nil ? "Email codes" : "Email codes: update the relay", isOn: $choices.includesEmailCodes)
            if choices.updatesEmailCodes {
                note("Uploads this version's relay Worker. Address, key and allowed senders stay as they are.")
            } else if choices.includesEmailCodes {
                if isEmailCodesConfigured { note("Starting over replaces this Mac's relay key.") }
                note("OTP emails forwarded from Gmail show up here. Needs a domain on Cloudflare.")
                emailCodesFields
            }
            if choices.configuredRelayDomain != nil, choices.includesEmailCodes {
                Toggle("Start over (new domain, address or senders)", isOn: $choices.startsEmailCodesOver)
                    .controlSize(.small)
                    .padding(.leading, 18)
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
                SecureField(tokenPlaceholder, text: $choices.apiToken)
                if let expiresAt = choices.keptTokenExpiresAt {
                    note("A token is kept on this Mac until \(expiresAt.formatted(date: .omitted, time: .shortened)). Leave this empty to use it.")
                } else {
                    Toggle("Keep on this Mac for 24 hours", isOn: $choices.keepsToken).controlSize(.small)
                }
                if choices.includesBackup || choices.includesEmailCodes {
                    SetupGuideView(guide: CloudflareTokenGuide.guide(for: choices.scope))
                }
            }
        }
    }

    private var tokenPlaceholder: String {
        choices.keptTokenExpiresAt == nil ? "Used for this setup only, unless kept below" : "Kept token (or paste a new one)"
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
