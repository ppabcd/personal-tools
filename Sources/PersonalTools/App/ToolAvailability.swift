import Foundation

/// Which optional tools the owner turned on. Money is on unless turned off; while it's off, bank
/// receipts aren't recorded and stay sealed on the relay until they expire (seven days).
@MainActor
final class ToolAvailability: ObservableObject {
    private static let moneyKey = "moneyEnabled"

    @Published var isMoneyEnabled: Bool {
        didSet { preferences.set(isMoneyEnabled, forKey: Self.moneyKey) }
    }

    private let preferences: UserDefaults

    init(preferences: UserDefaults = .standard) {
        self.preferences = preferences
        isMoneyEnabled = preferences.object(forKey: Self.moneyKey) as? Bool ?? true
    }

    func isAvailable(_ tool: Tool) -> Bool {
        tool != .transactions || isMoneyEnabled
    }
}
