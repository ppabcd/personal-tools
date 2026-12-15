import SwiftUI

struct EditSecretView: View {
    let onClose: () -> Void

    @EnvironmentObject private var store: SecretStore
    @State private var entry: SecretEntry
    @State private var pastedCodes = ""
    @State private var errorMessage: String?

    init(entry: SecretEntry, onClose: @escaping () -> Void) {
        self.onClose = onClose
        _entry = State(initialValue: entry)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            TextField("Website", text: $entry.title).textFieldStyle(.roundedBorder)
            TextField("Account (optional)", text: $entry.account).textFieldStyle(.roundedBorder)
            Divider()
            ScrollView {
                BackupCodesSection(
                    codes: Binding(get: { entry.backupCodes }, set: changeCodes),
                    pastedText: $pastedCodes,
                    onAddPasted: addPastedCodes,
                    onFailure: { errorMessage = $0 }
                )
            }
            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
            HStack {
                Spacer()
                Button("Save", action: saveChanges)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!entry.hasTitle)
            }
        }
        .padding(12)
    }

    private var header: some View {
        HStack {
            Text(store.contains(entry) ? "Edit secret" : "New secret").font(.headline)
            Spacer()
            Button("Cancel", action: onClose)
                .keyboardShortcut(.cancelAction)
        }
    }

    private var codesIncludingPasted: [BackupCode] {
        entry.backupCodes.merging(BackupCode.parsing(pastedText: pastedCodes))
    }

    /// Saved as they change, so closing the popover doesn't lose which ones are used.
    /// A new entry has nothing stored to change yet: its codes wait for Save.
    private func changeCodes(_ codes: [BackupCode]) {
        do {
            if store.contains(entry) {
                try store.setBackupCodes(codes, for: entry.id)
            }
            entry.backupCodes = codes
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func addPastedCodes() {
        changeCodes(codesIncludingPasted)
        if errorMessage == nil { pastedCodes = "" }
    }

    private func saveChanges() {
        entry.backupCodes = codesIncludingPasted
        do {
            try store.save(entry)
            onClose()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
