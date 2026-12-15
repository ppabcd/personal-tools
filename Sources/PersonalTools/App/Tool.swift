import SwiftUI

/// Every tool in the app. A new tool is a new case plus its view under Tools/.
enum Tool: String, CaseIterable, Identifiable {
    case twoFactor
    case emailCodes
    case secrets
    case devToolbox

    var id: String { rawValue }

    var title: String {
        switch self {
        case .twoFactor: "2FA"
        case .emailCodes: "Email"
        case .secrets: "Secrets"
        case .devToolbox: "Dev"
        }
    }

    var symbol: String {
        switch self {
        case .twoFactor: "key.fill"
        case .emailCodes: "envelope.fill"
        case .secrets: "lifepreserver.fill"
        case .devToolbox: "hammer.fill"
        }
    }
}

struct ToolPicker: View {
    @Binding var selection: Tool

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Tool.allCases) { tool in
                Button { selection = tool } label: { tab(for: tool) }
                    .buttonStyle(.plain)
            }
        }
    }

    private func tab(for tool: Tool) -> some View {
        HStack(spacing: 5) {
            Image(systemName: tool.symbol)
            Text(tool.title)
        }
        .fixedSize()
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(
            selection == tool ? Color.accentColor.opacity(0.18) : .clear,
            in: RoundedRectangle(cornerRadius: 6)
        )
    }
}
