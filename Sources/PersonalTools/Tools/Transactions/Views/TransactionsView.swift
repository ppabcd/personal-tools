import SwiftUI

/// The Transactions tab: receipts recorded from the owner's banks, newest first. The list is loaded
/// only while the tab is on screen.
struct TransactionsView: View {
    private enum Screen {
        case list
        case banks
    }

    @EnvironmentObject private var ledger: TransactionLedger
    @EnvironmentObject private var feed: EmailCodeFeed
    @State private var screen = Screen.list
    @State private var failure: String?
    @State private var month = MonthSummary.month(containing: .now)

    var body: some View {
        switch screen {
        case .banks:
            TransactionBanksView(onClose: { screen = .list })
        case .list:
            list
                .onAppear(perform: ledger.reload)
                .onDisappear(perform: ledger.forget)
        }
    }

    private var list: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let message = failure ?? ledger.loadError { ErrorBanner(message: message) }
            if ledger.entries.isEmpty {
                emptyState
            } else if monthEntries.isEmpty {
                StatusMessageView(symbol: "calendar", message: "Nothing recorded this month.", action: nil)
            } else {
                entries
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 6) {
            MonthHeader(month: $month, summary: MonthSummary(of: ledger.entries, in: month))
            Spacer()
            Button { attempt(ledger.rereadAll) } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless)
                .help("Read every stored receipt again with the current templates")
            Button { screen = .banks } label: { Image(systemName: "gearshape") }
                .buttonStyle(.borderless)
                .help("Choose banks and set up the Gmail filter")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private var monthEntries: [LedgerEntry] {
        ledger.entries.filter { month.holds($0.occurredDate) }
    }

    @ViewBuilder
    private var emptyState: some View {
        if feed.state == .notConfigured {
            StatusMessageView(
                symbol: "creditcard",
                message: "Bank receipts arrive through the Email relay. Set it up in the Email tab first.",
                action: nil
            )
        } else {
            chooseBanksPrompt
        }
    }

    private var chooseBanksPrompt: some View {
        StatusMessageView(
            symbol: "tray",
            message: "No transactions yet. Choose your banks, then import the Gmail filter that screen saves.",
            action: .init(title: "Choose Banks…", onTap: { screen = .banks })
        )
    }

    private var entries: some View {
        List(monthEntries) { entry in
            TransactionRow(entry: entry)
                .contextMenu { menu(for: entry) }
        }
        .listStyle(.plain)
    }

    @ViewBuilder
    private func menu(for entry: LedgerEntry) -> some View {
        if entry.isOwnTransfer {
            Button("Not a Transfer to My Account") { attempt { try ledger.unmarkOwnTransfer(entry) } }
        }
        if entry.transaction != nil {
            Menu(entry.isOwnTransfer ? "Change My Bank" : "Mark as Transfer to My Account") { bankChoices(for: entry) }
        }
        if let remembered = ledger.ownAccount(matching: entry) {
            Button("Forget \(remembered.label) as My Account") { attempt { try ledger.forgetOwnAccount(remembered) } }
        } else if let account = OwnAccount(of: entry), entry.transaction?.kind != .expense {
            Button("Always Treat \(account.label) as My Account") { attempt { try ledger.rememberOwnAccount(of: entry) } }
        }
        Divider()
        Button("Delete", role: .destructive) { attempt { try ledger.delete(entry) } }
    }

    /// The bank the receipt names first, then the banks the app has templates for.
    @ViewBuilder
    private func bankChoices(for entry: LedgerEntry) -> some View {
        let named = entry.transaction?.counterpartyBank
        ForEach(([named].compactMap { $0 } + Self.knownBanks.filter { $0 != named }), id: \.self) { bank in
            Button(bank) { attempt { try ledger.markOwnTransfer(entry, toBank: bank) } }
        }
        Button("Other Bank") { attempt { try ledger.markOwnTransfer(entry, toBank: nil) } }
    }

    private static let knownBanks = TransactionSources
        .available(from: TemplateLibrary.bundledFolder.map(TemplateLibrary.templates(in:)) ?? [])
        .map(\.name)

    private func attempt(_ change: () throws -> Void) {
        do {
            try change()
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }
}
