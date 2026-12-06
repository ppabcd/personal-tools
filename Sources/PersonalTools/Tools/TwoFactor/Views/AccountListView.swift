import SwiftUI

struct AccountListView: View {
    private static let quickCopyNumbers = 1...9

    let onAdd: () -> Void
    let onEdit: (OTPAccount) -> Void
    let onOpenBackup: () -> Void

    @EnvironmentObject private var store: AccountStore
    @EnvironmentObject private var backup: BackupService
    @EnvironmentObject private var popoverController: PopoverController
    @State private var query = ""
    @State private var selectedIndex = 0
    @State private var accountPendingDeletion: OTPAccount?
    @State private var errorMessage: String?
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            Divider()
            listContent
                .frame(maxHeight: .infinity)
            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
            Divider()
            shortcutHints
        }
        .onAppear(perform: focusSearch)
        .onChange(of: popoverController.presentationCount, resetForNewPresentation)
        .onChange(of: query) { selectedIndex = 0 }
    }

    private var matchingAccounts: [OTPAccount] {
        store.accounts.filter { $0.matches(searchQuery: query) }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search accounts", text: $query)
                .textFieldStyle(.plain)
                .focused($isSearchFocused)
                .onSubmit(copySelectedCode)
                .onKeyPress(.downArrow) { moveSelection(by: 1) }
                .onKeyPress(.upArrow) { moveSelection(by: -1) }
                .onKeyPress(characters: .decimalDigits, action: copyByQuickShortcut)
            Button(action: onOpenBackup) {
                Image(systemName: backup.status.symbol).foregroundStyle(backup.status.tint)
            }
            .buttonStyle(.borderless)
            .help("R2 backup")
            Button(action: onAdd) { Image(systemName: "plus") }
                .buttonStyle(.borderless)
                .keyboardShortcut("n", modifiers: .command)
                .help("Add account (⌘N)")
        }
        .padding(10)
    }

    @ViewBuilder
    private var listContent: some View {
        if let loadError = store.loadError {
            StatusMessageView(
                symbol: "exclamationmark.triangle",
                message: "Couldn't read the Keychain.\n\(loadError)",
                action: .init(title: "Retry", onTap: store.reload)
            )
        } else if store.accounts.isEmpty {
            StatusMessageView(
                symbol: "key",
                message: "No accounts yet.\nAdd one from a QR code, otpauth link, or secret key.",
                action: .init(title: "Add account", onTap: onAdd)
            )
        } else if matchingAccounts.isEmpty {
            StatusMessageView(symbol: "magnifyingglass", message: "No match for “\(query)”", action: nil)
        } else {
            accountRows
        }
    }

    private var accountRows: some View {
        let accounts = matchingAccounts
        return TimelineView(.periodic(from: .now, by: 1)) { timeline in
            ScrollViewReader { scroller in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(accounts.indices, id: \.self) { position in
                            row(at: position, in: accounts, now: timeline.date)
                                .id(accounts[position].id)
                        }
                    }
                    .padding(6)
                }
                .onChange(of: selectedIndex) { scrollToSelection(using: scroller) }
            }
        }
    }

    @ViewBuilder
    private func row(at position: Int, in accounts: [OTPAccount], now: Date) -> some View {
        let account = accounts[position]
        if accountPendingDeletion == account {
            DeleteConfirmationRow(
                title: account.title,
                onCancel: { accountPendingDeletion = nil },
                onConfirm: { confirmDeletion(of: account) }
            )
        } else {
            AccountRow(
                account: account,
                now: now,
                isSelected: position == selectedIndex,
                quickCopyNumber: Self.quickCopyNumbers.contains(position + 1) ? position + 1 : nil
            )
            .onTapGesture { copyCurrentCode(of: account) }
            .onHover { isHovering in if isHovering { selectedIndex = position } }
            .contextMenu { contextMenu(for: account) }
        }
    }

    @ViewBuilder
    private func contextMenu(for account: OTPAccount) -> some View {
        Button("Copy Code") { copyCurrentCode(of: account) }
        Button("Copy Next Code") { copyNextCode(of: account) }
        Divider()
        Button("Edit…") { onEdit(account) }
        Button("Move Up") { applyStoreChange { try store.move(account, by: -1) } }
        Button("Move Down") { applyStoreChange { try store.move(account, by: 1) } }
        Divider()
        Button("Delete…", role: .destructive) { accountPendingDeletion = account }
    }

    private var shortcutHints: some View {
        Text("↩ copy  ·  ⌘1–9 quick copy  ·  ⌘N add  ·  \(HotKeyShortcut.openPopover.displayText) open")
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .padding(6)
    }

    private func copySelectedCode() {
        guard matchingAccounts.indices.contains(selectedIndex) else { return }
        copyCurrentCode(of: matchingAccounts[selectedIndex])
    }

    private func copyCurrentCode(of account: OTPAccount) {
        copyCode(of: account, at: Date())
    }

    private func copyNextCode(of account: OTPAccount) {
        copyCode(of: account, at: Date().addingTimeInterval(TimeInterval(account.period)))
    }

    private func copyCode(of account: OTPAccount, at date: Date) {
        SensitiveClipboard.copy(account.code(at: date))
        popoverController.dismiss()
        popoverController.showCopiedConfirmation()
    }

    private func copyByQuickShortcut(_ press: KeyPress) -> KeyPress.Result {
        guard let account = quickCopyAccount(for: press) else { return .ignored }
        copyCurrentCode(of: account)
        return .handled
    }

    private func quickCopyAccount(for press: KeyPress) -> OTPAccount? {
        guard press.modifiers.contains(.command), let number = Int(press.characters) else { return nil }
        guard Self.quickCopyNumbers.contains(number) else { return nil }
        let accounts = matchingAccounts
        return accounts.indices.contains(number - 1) ? accounts[number - 1] : nil
    }

    private func moveSelection(by step: Int) -> KeyPress.Result {
        let lastIndex = max(matchingAccounts.count - 1, 0)
        selectedIndex = min(max(selectedIndex + step, 0), lastIndex)
        return .handled
    }

    private func scrollToSelection(using scroller: ScrollViewProxy) {
        guard matchingAccounts.indices.contains(selectedIndex) else { return }
        scroller.scrollTo(matchingAccounts[selectedIndex].id)
    }

    private func confirmDeletion(of account: OTPAccount) {
        applyStoreChange { try store.delete(account) }
        accountPendingDeletion = nil
    }

    private func applyStoreChange(_ change: () throws -> Void) {
        do {
            try change()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func resetForNewPresentation() {
        query = ""
        selectedIndex = 0
        accountPendingDeletion = nil
        errorMessage = nil
        focusSearch()
    }

    /// Focus only sticks once the popover window is key, which happens after this view updates.
    private func focusSearch() {
        DispatchQueue.main.async { isSearchFocused = true }
    }
}
