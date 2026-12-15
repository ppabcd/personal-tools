import SwiftUI

struct SecretListView: View {
    let onAdd: () -> Void
    let onOpen: (SecretEntry) -> Void

    @EnvironmentObject private var store: SecretStore
    @State private var query = ""
    @State private var entryPendingDeletion: SecretEntry?
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            Divider()
            listContent
                .frame(maxHeight: .infinity)
            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
        }
    }

    private var matchingEntries: [SecretEntry] {
        store.entries
            .filter { $0.matches(searchQuery: query) }
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search secrets", text: $query)
                .textFieldStyle(.plain)
            Button(action: onAdd) { Image(systemName: "plus") }
                .buttonStyle(.borderless)
                .keyboardShortcut("n", modifiers: .command)
                .help("Add backup codes (⌘N)")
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
        } else if store.entries.isEmpty {
            StatusMessageView(
                symbol: "lifepreserver",
                message: "No secrets yet.\nKeep backup codes here for sites that send their codes by email or SMS.",
                action: .init(title: "Add backup codes", onTap: onAdd)
            )
        } else if matchingEntries.isEmpty {
            StatusMessageView(symbol: "magnifyingglass", message: "No match for “\(query)”", action: nil)
        } else {
            entryRows
        }
    }

    private var entryRows: some View {
        ScrollView {
            LazyVStack(spacing: 2) {
                ForEach(matchingEntries) { row(for: $0) }
            }
            .padding(6)
        }
    }

    @ViewBuilder
    private func row(for entry: SecretEntry) -> some View {
        if entryPendingDeletion == entry {
            DeleteConfirmationRow(
                title: entry.title,
                onCancel: { entryPendingDeletion = nil },
                onConfirm: { confirmDeletion(of: entry) }
            )
        } else {
            Button { onOpen(entry) } label: { SecretRow(entry: entry) }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Open…") { onOpen(entry) }
                    Button("Delete…", role: .destructive) { entryPendingDeletion = entry }
                }
        }
    }

    private func confirmDeletion(of entry: SecretEntry) {
        do {
            try store.delete(entry)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        entryPendingDeletion = nil
    }
}

private struct SecretRow: View {
    let entry: SecretEntry

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).fontWeight(.semibold).lineLimit(1)
                if !entry.account.isEmpty {
                    Text(entry.account)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if !entry.backupCodes.isEmpty {
                BackupCodesBadge(unusedCount: entry.backupCodes.unusedCount)
            }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(isHovering ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
    }
}
