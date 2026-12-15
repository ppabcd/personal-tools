import SwiftUI

/// The website's own backup codes for one account: hidden until asked for, each one copied or ticked off.
struct BackupCodesSection: View {
    @Binding var codes: [BackupCode]
    @Binding var pastedText: String
    let onAddPasted: () -> Void
    let onFailure: (String) -> Void

    @EnvironmentObject private var popoverController: PopoverController
    @State private var isRevealed = false
    @State private var isConfirmingRemoval = false
    @State private var copiedCode: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if isRevealed {
                codeRows
            }
            pasteField
        }
    }

    private var header: some View {
        HStack {
            Text("Backup codes").font(.subheadline.weight(.semibold))
            if !codes.isEmpty {
                Text("\(codes.unusedCount) of \(codes.count) left")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !codes.isEmpty {
                Button(isRevealed ? "Hide" : "Show") {
                    isRevealed.toggle()
                    isConfirmingRemoval = false
                }
                .controlSize(.small)
            }
        }
    }

    private var codeRows: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach($codes, id: \.text) { $code in
                HStack {
                    Text(code.text)
                        .font(.system(.body, design: .monospaced))
                        .strikethrough(code.isUsed)
                        .foregroundStyle(code.isUsed ? .secondary : .primary)
                    Spacer()
                    Toggle("Used", isOn: $code.isUsed)
                        .toggleStyle(.checkbox)
                        .font(.caption)
                    copyButton(for: code)
                }
            }
            removalControls
        }
    }

    private func copyButton(for code: BackupCode) -> some View {
        Button {
            SensitiveClipboard.copy(code.text)
            copiedCode = code.text
        } label: {
            Image(systemName: copiedCode == code.text ? "checkmark" : "doc.on.doc")
        }
        .buttonStyle(.borderless)
        .help("Copy backup code")
    }

    @ViewBuilder
    private var removalControls: some View {
        if isConfirmingRemoval {
            DeleteConfirmationRow(
                title: "all \(codes.count) backup codes",
                onCancel: { isConfirmingRemoval = false },
                onConfirm: removeAll
            )
        } else {
            Button("Remove All…", role: .destructive) { isConfirmingRemoval = true }
                .buttonStyle(.link)
                .font(.caption)
        }
    }

    private var pasteField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Paste the codes from the website, or choose the file it gave you.")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextEditor(text: $pastedText)
                .font(.system(.body, design: .monospaced))
                .frame(height: 64)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.3)))
            HStack {
                Button("Choose File…", action: chooseFile)
                Button("Add Codes", action: onAddPasted)
                    .disabled(BackupCode.parsing(pastedText: pastedText).isEmpty)
            }
            .controlSize(.small)
        }
    }

    private func chooseFile() {
        popoverController.keepOpen {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = BackupCodeFile.contentTypes
            guard panel.runModal() == .OK, let url = panel.url else { return }
            fillPasteField(fromFileAt: url)
        }
    }

    /// The codes go to the text field first, so anything misread can be fixed before it's added.
    private func fillPasteField(fromFileAt url: URL) {
        do {
            let found = try BackupCodeFile.codes(at: url)
            let alreadyTyped = BackupCode.parsing(pastedText: pastedText)
            pastedText = alreadyTyped.merging(found).map(\.text).joined(separator: "\n")
        } catch {
            onFailure(error.localizedDescription)
        }
    }

    private func removeAll() {
        codes = []
        isRevealed = false
        isConfirmingRemoval = false
    }
}

struct BackupCodesBadge: View {
    let unusedCount: Int

    var body: some View {
        Label("\(unusedCount)", systemImage: "lifepreserver")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(unusedCount == 0 ? .orange : .secondary)
            .help("\(unusedCount) backup code(s) left")
    }
}
