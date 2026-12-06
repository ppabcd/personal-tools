import SwiftUI

struct EditAccountView: View {
    let onClose: () -> Void

    @EnvironmentObject private var store: AccountStore
    @State private var account: OTPAccount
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
            if let errorMessage {
                ErrorBanner(message: errorMessage)
            }
            Spacer()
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

    private func saveChanges() {
        do {
            try store.update(account)
            onClose()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
