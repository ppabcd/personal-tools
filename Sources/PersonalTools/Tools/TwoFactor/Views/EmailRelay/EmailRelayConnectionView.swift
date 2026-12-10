import SwiftUI
import UniformTypeIdentifiers

/// After setup: what to do in Gmail, plus reconfigure / disconnect.
struct EmailRelayConnectionView: View {
    private static let gmailForwardingURL = URL(string: "https://mail.google.com/mail/u/0/#settings/fwdandpop")
    private static let gmailFiltersURL = URL(string: "https://mail.google.com/mail/u/0/#settings/filters")

    let onClose: () -> Void
    let onReconfigure: () -> Void

    @EnvironmentObject private var feed: EmailCodeFeed
    @EnvironmentObject private var popoverController: PopoverController
    @State private var isConfirmingDisconnect = false
    @State private var failure: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Email Codes").font(.headline)
                    Spacer()
                    Button("Done", action: onClose).keyboardShortcut(.cancelAction)
                }
                addressRow
                RelaySendersSection()
                gmailSteps
                Divider()
                RelayAutoUpdateSection()
                Divider()
                maintenance
                if let failure { ErrorBanner(message: failure) }
            }
            .padding(12)
        }
    }

    private var addressRow: some View {
        HStack {
            Text(feed.relayAddress ?? "").font(.system(.callout, design: .monospaced)).textSelection(.enabled)
            Spacer()
            Button("Copy") { copyPlain(feed.relayAddress ?? "") }
        }
    }

    private var gmailSteps: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("In Gmail").font(.subheadline.weight(.semibold))
            step(1, "From each account above, add the relay address as a forwarding address.", link: ("Open Forwarding", Self.gmailForwardingURL))
            step(2, "Gmail emails a confirmation code to it: it appears in the Email tab. Enter it in Gmail.", link: nil)
            step(3, "Once confirmed, save the filter file and import it: Filters → Import filters → "
                 + "choose the file → Open file → Create filters.", link: ("Open Filters", Self.gmailFiltersURL))
            HStack {
                Button("Save Gmail Filter File…", action: saveFilterFile)
                Spacer()
                Button("Copy Search Instead") { copyPlain(GmailFilterFile.searchQuery) }
                    .buttonStyle(.link).font(.caption)
                    .help("To make the filter by hand: paste into “Has the words”, then choose “Forward it to”.")
            }
            .controlSize(.small)
        }
    }

    private func step(_ number: Int, _ text: String, link: (String, URL?)?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(number). \(text)").font(.callout).fixedSize(horizontal: false, vertical: true)
            if let link, let url = link.1 {
                Link(link.0, destination: url).font(.caption)
            }
        }
    }

    private var maintenance: some View {
        HStack {
            Button("Set Up Again…", action: onReconfigure)
            Spacer()
            if isConfirmingDisconnect {
                Button("Cancel") { isConfirmingDisconnect = false }
                Button("Disconnect", role: .destructive, action: disconnect)
            } else {
                Button("Disconnect This Mac…") { isConfirmingDisconnect = true }
            }
        }
        .controlSize(.small)
    }

    /// Removes only this Mac's key; the Worker stays deployed but can no longer reach anyone.
    private func disconnect() {
        do {
            try feed.forget()
            onClose()
        } catch {
            failure = error.localizedDescription
        }
    }

    /// Gmail only keeps the forward action for an address it has already confirmed (step 2).
    private func saveFilterFile() {
        guard let relayAddress = feed.relayAddress else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = GmailFilterFile.suggestedFilename
        panel.allowedContentTypes = [.xml]
        var response = NSApplication.ModalResponse.cancel
        popoverController.keepOpen { response = panel.runModal() }
        guard response == .OK, let url = panel.url else { return }
        do {
            try GmailFilterFile.contents(forwardingTo: relayAddress).write(to: url, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            failure = error.localizedDescription
        }
    }

    /// An address and a search query aren't secrets, so the regular clipboard is fine.
    private func copyPlain(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
