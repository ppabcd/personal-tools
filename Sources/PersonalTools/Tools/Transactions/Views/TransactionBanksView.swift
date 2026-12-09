import SwiftUI
import UniformTypeIdentifiers

/// Which banks' receipts are recorded: the choice becomes the relay's transaction sender list and
/// the Gmail filter that forwards those senders to the transaction address.
struct TransactionBanksView: View {
    private static let gmailFiltersURL = URL(string: "https://mail.google.com/mail/u/0/#settings/filters")

    let onClose: () -> Void

    @EnvironmentObject private var feed: EmailCodeFeed
    @EnvironmentObject private var popoverController: PopoverController
    @State private var sources: [ReceiptSource] = []
    @State private var chosen: Set<String> = []
    @State private var isBusy = true
    @State private var failure: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Banks").font(.headline)
                    if isBusy { ProgressView().controlSize(.mini) }
                    Spacer()
                    Button("Done", action: onClose).keyboardShortcut(.cancelAction)
                }
                bankToggles
                Divider()
                gmailSection
                if let failure { ErrorBanner(message: failure) }
            }
            .padding(12)
        }
        .task { await load() }
    }

    private var bankToggles: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Record receipts from").font(.subheadline.weight(.semibold))
            ForEach(sources) { source in
                Toggle(isOn: binding(for: source)) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(source.name) · \(source.country.uppercased())").font(.callout)
                        Text(source.senders.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .disabled(isBusy)
    }

    @ViewBuilder
    private var gmailSection: some View {
        if let address = (try? feed.currentConfig())?.transactionAddress {
            VStack(alignment: .leading, spacing: 8) {
                Text("In Gmail").font(.subheadline.weight(.semibold))
                Text("1. Add \(address) as a forwarding address. Gmail's confirmation code appears in the Email tab.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                Text("2. Save the filter file and import it: Filters → Import filters → choose the file → Create filters.")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Save Gmail Filter File…") { saveFilterFile(forwardingTo: address) }
                        .disabled(chosen.isEmpty)
                    Spacer()
                    if let url = Self.gmailFiltersURL { Link("Open Filters", destination: url).font(.caption) }
                }
                .controlSize(.small)
            }
        } else {
            Text("The transaction address isn't routed yet. In the Email tab, open the gear → Set Up Again… "
                 + "with a setup token: it adds the routing rule and keeps your codes and keys.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func binding(for source: ReceiptSource) -> Binding<Bool> {
        Binding(
            get: { chosen.contains(source.id) },
            set: { isOn in
                var updated = chosen
                if isOn { updated.insert(source.id) } else { updated.remove(source.id) }
                Task { await save(updated) }
            }
        )
    }

    private func load() async {
        sources = TransactionSources.available(from: TemplateLibrary.bundledFolder.map(TemplateLibrary.templates(in:)) ?? [])
        do {
            chosen = TransactionSources.chosen(sources, relayList: try await relaySenders().current())
        } catch {
            failure = error.localizedDescription
        }
        isBusy = false
    }

    private func save(_ updated: Set<String>) async {
        isBusy = true
        defer { isBusy = false }
        do {
            let list = try await relaySenders().replace(with: TransactionSources.senders(of: sources, chosen: updated))
            chosen = TransactionSources.chosen(sources, relayList: list)
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }

    private func relaySenders() throws -> RelaySenders {
        guard let config = try feed.currentConfig() else { throw EmailRelayError.notConfigured }
        return RelaySenders(config: config, path: RelaySenders.transactionSendersPath)
    }

    private func saveFilterFile(forwardingTo address: String) {
        let filter = TransactionSources.gmailFilter(senders: TransactionSources.senders(of: sources, chosen: chosen), address: address)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "personal-tools-transactions-filter.xml"
        panel.allowedContentTypes = [.xml]
        var response = NSApplication.ModalResponse.cancel
        popoverController.keepOpen { response = panel.runModal() }
        guard response == .OK, let url = panel.url else { return }
        do {
            try GmailFilterFile.contents(for: filter).write(to: url, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            failure = error.localizedDescription
        }
    }
}
