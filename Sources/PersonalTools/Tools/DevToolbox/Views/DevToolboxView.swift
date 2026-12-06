import SwiftUI

/// Small developer conversions, all on this Mac: nothing typed here leaves it or is saved.
struct DevToolboxView: View {
    @State private var tool = DevTool.auto
    @State private var input: String
    @State private var regenerationCount = 0
    @FocusState private var isInputFocused: Bool

    init(initialInput: String = "") {
        _input = State(initialValue: initialInput)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            toolbar
            inputField
            ScrollView {
                results.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
        .onAppear { isInputFocused = true }
        .onDisappear { input = "" } // tokens pasted here shouldn't linger in memory
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            Picker("Tool", selection: $tool) {
                ForEach(DevTool.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            Spacer()
            Button("Paste", action: pasteFromClipboard).keyboardShortcut("v", modifiers: [.command, .shift])
            Button("Clear") { input = "" }.disabled(input.isEmpty)
        }
        .controlSize(.small)
    }

    private var inputField: some View {
        TextField(tool.placeholder, text: $input, axis: .vertical)
            .lineLimit(3...6)
            .font(.system(.callout, design: .monospaced))
            .textFieldStyle(.roundedBorder)
            .autocorrectionDisabled()
            .focused($isInputFocused)
    }

    @ViewBuilder
    private var results: some View {
        let isEmpty = input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if isEmpty && !tool.acceptsEmptyInput && tool != .auto {
            hint("Type or paste something above.")
        } else {
            outcome
        }
    }

    @ViewBuilder
    private var outcome: some View {
        let _ = regenerationCount // a fresh UUID / "now" on every press of Regenerate
        switch Result(catching: { try tool.outputs(for: input) }) {
        case .success(let outputs):
            VStack(alignment: .leading, spacing: 8) {
                detectedLabel
                ForEach(outputs) { DevOutputRow(output: $0, isConcealed: tool.copiesConcealed(for: input)) }
                if tool.acceptsEmptyInput || DevTool.detected(in: input).acceptsEmptyInput && tool == .auto {
                    Button("Regenerate") { regenerationCount += 1 }.controlSize(.small)
                }
            }
        case .failure(let error):
            ErrorBanner(message: error.localizedDescription)
        }
    }

    @ViewBuilder
    private var detectedLabel: some View {
        if tool == .auto {
            Text("Detected: \(DevTool.detected(in: input).title)")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }

    private func pasteFromClipboard() {
        input = NSPasteboard.general.string(forType: .string) ?? input
    }
}

struct DevOutputRow: View {
    let output: DevOutput
    let isConcealed: Bool

    @State private var didCopy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(output.label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Button(didCopy ? "Copied" : "Copy", action: copy)
                    .controlSize(.mini)
                    .help(isConcealed ? "Cleared from the clipboard after 30 seconds" : "Copy")
            }
            Text(output.value)
                .font(.system(output.isMultiline ? .caption : .callout, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
        }
        .onChange(of: output.value) { didCopy = false }
    }

    private func copy() {
        if isConcealed {
            SensitiveClipboard.copy(output.value)
        } else {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(output.value, forType: .string)
        }
        didCopy = true
    }
}
