import SwiftUI

struct EmailCodeRow: View {
    let emailCode: EmailCode
    let now: Date
    let quickCopyNumber: Int?
    let onCopy: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: onCopy) {
            HStack(alignment: .center, spacing: 10) {
                details
                Spacer(minLength: 4)
                codeLabel
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .background(isHovered ? Color.primary.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .disabled(!emailCode.isActionable)
        .onHover { isHovered = $0 }
        .modifier(QuickCopyShortcut(number: quickCopyNumber))
        .help(helpText)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(emailCode.sender).font(.callout.weight(.medium)).lineLimit(1)
            Text(emailCode.subject).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(ageDescription).font(.caption2).foregroundStyle(.tertiary)
        }
    }

    @ViewBuilder
    private var codeLabel: some View {
        if let readable = emailCode.readableCode {
            Text(readable)
                .font(.system(.title3, design: .monospaced).weight(.semibold))
                .foregroundStyle(isHovered ? Color.accentColor : .primary)
        } else if emailCode.confirmationLink != nil {
            Label("Open link", systemImage: "arrow.up.right.square")
                .font(.callout.weight(.semibold))
                .foregroundStyle(Color.accentColor)
        } else {
            Text("no code").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var helpText: String {
        if emailCode.code != nil { return "Copy code" }
        if emailCode.confirmationLink != nil { return "Open Gmail's confirmation page in your browser" }
        return "No code found in this email"
    }

    private var ageDescription: String {
        let minutesLeft = max(0, Int(emailCode.expiresAt.timeIntervalSince(now) / 60))
        let received = emailCode.receivedAt.formatted(date: .omitted, time: .shortened)
        let number = quickCopyNumber.map { "  ·  ⌘\($0)" } ?? ""
        return "\(received)  ·  gone in \(minutesLeft + 1) min\(number)"
    }
}

private struct QuickCopyShortcut: ViewModifier {
    let number: Int?

    func body(content: Content) -> some View {
        if let number, let key = String(number).first {
            content.keyboardShortcut(KeyEquivalent(key), modifiers: .command)
        } else {
            content
        }
    }
}
