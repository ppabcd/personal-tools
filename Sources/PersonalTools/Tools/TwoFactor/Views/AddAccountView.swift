import SwiftUI

struct AddAccountView: View {
    private static let cameraPrompt = "Point the camera at the QR code."

    let onClose: () -> Void

    @EnvironmentObject private var store: AccountStore
    @State private var pastedText = ""
    @State private var manualLabel = AccountLabel.empty
    @State private var errorMessage: String?
    @State private var isScanningWithCamera = false
    @State private var scannedAccountCount = 0
    @State private var cameraStatus = AddAccountView.cameraPrompt

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if isScanningWithCamera {
                CameraScanView(statusText: cameraStatus, onPayload: addAccounts(fromScannedPayload:), onDone: finishCameraScan)
            } else {
                importForm
            }
        }
        .padding(12)
        .onAppear(perform: prefillLinkFromClipboard)
    }

    private var header: some View {
        HStack {
            Text(isScanningWithCamera ? "Scan QR code" : "Add account").font(.headline)
            Spacer()
            Button("Cancel", action: onClose)
                .keyboardShortcut(.cancelAction)
        }
    }

    @ViewBuilder
    private var importForm: some View {
        QRImportZone(
            onImageReady: addAccounts(fromQRImage:),
            onFailure: showError,
            onScanWithCamera: startCameraScan
        )
        pastedTextSection
        if let errorMessage {
            ErrorBanner(message: errorMessage)
        }
        Spacer()
        addButtonRow
    }

    @ViewBuilder
    private var pastedTextSection: some View {
        Text("…or paste an otpauth:// link or secret key")
            .font(.caption)
            .foregroundStyle(.secondary)
        TextField("otpauth://totp/… or JBSWY3DPEHPK3PXP", text: $pastedText, axis: .vertical)
            .lineLimit(2...4)
            .textFieldStyle(.roundedBorder)
            .onSubmit(addAccountsFromPastedText)
        if needsManualLabel {
            TextField("Issuer (e.g. GitHub)", text: $manualLabel.issuer)
                .textFieldStyle(.roundedBorder)
            TextField("Account (e.g. you@email.com)", text: $manualLabel.name)
                .textFieldStyle(.roundedBorder)
        }
    }

    private var addButtonRow: some View {
        HStack {
            Spacer()
            Button("Add", action: addAccountsFromPastedText)
                .keyboardShortcut(.defaultAction)
                .disabled(isPastedTextBlank)
        }
    }

    private var isPastedTextBlank: Bool {
        pastedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var needsManualLabel: Bool {
        !isPastedTextBlank && OTPInputKind(of: pastedText) == .secretKey
    }

    /// Only otpauth links: arbitrary clipboard text is never pulled in on its own.
    private func prefillLinkFromClipboard() {
        guard let copiedText = NSPasteboard.general.string(forType: .string) else { return }
        guard OTPInputKind(of: copiedText) != .secretKey else { return }
        pastedText = copiedText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func addAccountsFromPastedText() {
        saveAccounts { try OTPImport.accounts(from: pastedText, manualLabel: manualLabel) }
    }

    private func addAccounts(fromQRImage image: NSImage) {
        let payloads = QRCodeReader().payloads(in: image)
        guard !payloads.isEmpty else { return showError("No QR code found in that image.") }
        saveAccounts { try payloads.flatMap { try OTPImport.accounts(from: $0) } }
    }

    private func saveAccounts(parsedBy parseAccounts: () throws -> [OTPAccount]) {
        do {
            let outcome = try store.add(parseAccounts())
            finish(with: outcome)
        } catch {
            showError(error.localizedDescription)
        }
    }

    private func finish(with outcome: ImportOutcome) {
        guard outcome.addedCount > 0 else { return showError("Already added, nothing new.") }
        onClose()
    }

    private func showError(_ message: String) {
        errorMessage = message
    }

    // MARK: Camera

    private func startCameraScan() {
        scannedAccountCount = 0
        cameraStatus = Self.cameraPrompt
        isScanningWithCamera = true
    }

    /// A single setup QR closes right away; an authenticator export can span several QR codes,
    /// so the camera stays on and keeps a running count until Done.
    private func addAccounts(fromScannedPayload payload: String) {
        let kind = OTPInputKind(of: payload)
        guard kind != .secretKey else { return cameraStatus = "That QR code isn't a 2FA code." }
        do {
            let outcome = try store.add(OTPImport.accounts(from: payload))
            scannedAccountCount += outcome.addedCount
            if kind == .otpauthLink && outcome.addedCount > 0 { return onClose() }
            cameraStatus = scanProgressText(for: outcome)
        } catch {
            cameraStatus = error.localizedDescription
        }
    }

    private func scanProgressText(for outcome: ImportOutcome) -> String {
        let skipped = outcome.duplicateCount > 0 ? " (\(outcome.duplicateCount) already there)" : ""
        return "Added \(scannedAccountCount) account(s)\(skipped).\nScan the next QR code, or press Done."
    }

    private func finishCameraScan() {
        guard scannedAccountCount == 0 else { return onClose() }
        isScanningWithCamera = false
    }
}
