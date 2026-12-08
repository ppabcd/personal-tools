import SwiftUI

/// The Email tab: codes forwarded to the owner's relay, or the setup wizard when there's none yet.
struct EmailCodesView: View {
    private enum Screen {
        case codes
        case connection
    }

    @EnvironmentObject private var feed: EmailCodeFeed
    @EnvironmentObject private var popoverController: PopoverController
    @EnvironmentObject private var cloudflareSetup: CloudflareSetupSession
    @EnvironmentObject private var relayUpdates: RelayAutoUpdater
    @State private var screen = Screen.codes

    var body: some View {
        switch screen {
        case .connection:
            EmailRelayConnectionView(onClose: { screen = .codes }, onReconfigure: { beginSetup() })
        case .codes where feed.state == .notConfigured:
            EmailRelayIntroView(onSetUp: beginSetup)
        case .codes:
            codeList
        }
    }

    private var codeList: some View {
        VStack(spacing: 0) {
            listHeader
            Divider()
            TimelineView(.periodic(from: .now, by: 1)) { context in
                codes(at: context.date)
            }
        }
    }

    private var listHeader: some View {
        HStack(spacing: 6) {
            ConnectionBadge(state: feed.state)
            Text(feed.relayAddress ?? "")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            if relayUpdates.isUpdating {
                ProgressView().controlSize(.mini).help("Updating the relay Worker…")
            } else if relayUpdates.isWorkerOutdated {
                Button("Update relay", action: beginSetup)
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .help("This app carries a newer relay Worker. Updating needs only a Cloudflare API token.")
            }
            Button { screen = .connection } label: { Image(systemName: "gearshape") }
                .buttonStyle(.borderless)
                .help("Relay settings and Gmail instructions")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func codes(at date: Date) -> some View {
        let active = feed.activeCodes(at: date)
        if active.isEmpty {
            StatusMessageView(
                symbol: "envelope.open",
                message: "Codes from forwarded emails show up here and as a notification.",
                action: .init(title: "How to Forward from Gmail") { screen = .connection }
            )
        } else {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(active.enumerated()), id: \.element.id) { index, emailCode in
                        EmailCodeRow(emailCode: emailCode, now: date, quickCopyNumber: index < 9 ? index + 1 : nil) {
                            copy(emailCode)
                        }
                    }
                }
                .padding(6)
            }
        }
    }

    private func beginSetup() {
        cloudflareSetup.begin(.init(backup: feed.state == .notConfigured, emailCodes: true))
    }

    private func copy(_ emailCode: EmailCode) {
        if let code = emailCode.code {
            SensitiveClipboard.copy(code)
            popoverController.showCopiedConfirmation()
        } else if let link = emailCode.confirmationLink {
            NSWorkspace.shared.open(link)
        } else {
            return
        }
        feed.markUsed(emailCode)
        popoverController.dismiss()
    }
}

private struct ConnectionBadge: View {
    let state: EmailCodeFeed.ConnectionState

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .help(description)
    }

    private var color: Color {
        switch state {
        case .connected: .green
        case .connecting: .yellow
        case .offline, .notConfigured: .red
        }
    }

    private var description: String {
        switch state {
        case .connected: "Connected to your relay"
        case .connecting: "Connecting…"
        case .offline(let reason): "Offline, retrying: \(reason)"
        case .notConfigured: "Not set up"
        }
    }
}

private struct EmailRelayIntroView: View {
    let onSetUp: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Email codes").font(.headline)
            Text("Forward OTP emails from Gmail to an address on your own Cloudflare domain. "
                 + "A Worker in your account passes each email here, encrypted so only this Mac can read it, "
                 + "and this Mac picks out the code. Nothing readable is kept, and codes vanish after 10 minutes.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("You need a domain on Cloudflare and a Cloudflare API token, not stored unless you choose to keep it for a day. "
                 + "The same token can also set up the 2FA backup.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Set Up Email Codes…", action: onSetUp)
                .keyboardShortcut(.defaultAction)
            Spacer()
        }
        .padding(12)
    }
}
