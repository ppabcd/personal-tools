import SwiftUI

/// Every tool in the app. A new tool is a new case plus its view under Tools/.
enum Tool: String, CaseIterable, Identifiable {
    case twoFactor
    case emailCodes
    case transactions
    case devToolbox

    var id: String { rawValue }

    var title: String {
        switch self {
        case .twoFactor: "2FA"
        case .emailCodes: "Email"
        case .transactions: "Money"
        case .devToolbox: "Dev"
        }
    }

    var symbol: String {
        switch self {
        case .twoFactor: "key.fill"
        case .emailCodes: "envelope.fill"
        case .transactions: "creditcard.fill"
        case .devToolbox: "hammer.fill"
        }
    }
}

struct ToolPicker: View {
    @Binding var selection: Tool
    @EnvironmentObject private var availability: ToolAvailability

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Tool.allCases.filter(availability.isAvailable)) { tool in
                Button { selection = tool } label: { tab(for: tool) }
                    .buttonStyle(.plain)
                    .help(tool.title)
            }
        }
    }

    /// Only the chosen tab spells out its name, so every tab fits on one line in the popover.
    private func tab(for tool: Tool) -> some View {
        Label(tool.title, systemImage: tool.symbol)
            .labelStyle(TabLabelStyle(showsTitle: selection == tool))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                selection == tool ? Color.accentColor.opacity(0.18) : .clear,
                in: RoundedRectangle(cornerRadius: 6)
            )
    }
}

private struct TabLabelStyle: LabelStyle {
    let showsTitle: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon
            if showsTitle { configuration.title }
        }
    }
}
