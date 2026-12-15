import SwiftUI

struct EditAccountView: View {
    let onClose: () -> Void

    @EnvironmentObject private var store: AccountStore
    @State private var account: OTPAccount
    @State private var pastedCodes = ""
    @State private var errorMessage: String?

    init(account: OTPAccount, onClose: @escaping () -> Void) {
        self.onClose = onClose
        _account = State(initialValue: account)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            TextField("Issuer", text: $account.issuer).textFieldStyle(.roundedBorder)
            TextField("Account", text: $account.name).textFieldStyle(.roundedBorder)
            Text("\(account.digits) digits · \(account.period)s · \(account.algorithm.rawValue.uppercased())")
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            ScrollView {
                BackupCodesSection(
                    codes: savedCodes,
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
            }
        }
        .padding(12)
    }

    private var header: some View {
        HStack {
            Text("Edit account").font(.headline)
            Spacer()
            Button("Cancel", action: onClose)
                .keyboardShortcut(.cancelAction)
        }
    }

    /// Codes are saved as they change: closing the popover must not lose which ones are used.
    private var savedCodes: Binding<[BackupCode]> {
        Binding(get: { account.backupCodes }, set: saveCodes)
    }

    private func saveCodes(_ codes: [BackupCode]) {
        do {
            try store.setBackupCodes(codes, for: account.id)
            account.backupCodes = codes
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func addPastedCodes() {
        saveCodes(codesIncludingPasted)
        if errorMessage == nil { pastedCodes = "" }
    }

    private var codesIncludingPasted: [BackupCode] {
        account.backupCodes.merging(BackupCode.parsing(pastedText: pastedCodes))
    }

    private func saveChanges() {
        account.backupCodes = codesIncludingPasted
        do {
            try store.update(account)
            onClose()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
