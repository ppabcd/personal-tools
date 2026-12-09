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
            } else {
                entries
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("\(ledger.entries.count) recorded").font(.caption).foregroundStyle(.secondary)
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
        List(ledger.entries) { entry in
            TransactionRow(entry: entry)
                .contextMenu {
                    Button("Delete", role: .destructive) { attempt { try ledger.delete(entry) } }
                }
        }
        .listStyle(.plain)
    }

    private func attempt(_ change: () throws -> Void) {
        do {
            try change()
            failure = nil
        } catch {
            failure = error.localizedDescription
        }
    }
}
