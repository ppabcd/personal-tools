import Foundation

/// The browser extension switch. Off by default: until the owner turns it on, nothing is
/// registered with any browser and no local socket is listening.
@MainActor
final class BrowserIntegration: ObservableObject {
    private static let enabledKey = "browserExtensionEnabled"

    @Published private(set) var isEnabled: Bool

    let installer = BrowserExtensionInstaller()
    private let bridge: BrowserBridge
    private let preferences: UserDefaults
    private var server: BrowserRequestServer?

    init(bridge: BrowserBridge, preferences: UserDefaults = .standard) {
        self.bridge = bridge
        self.preferences = preferences
        isEnabled = preferences.bool(forKey: Self.enabledKey)
    }

    /// Re-installs on every launch so the host path follows the app if it moved.
    func resumeIfEnabled() {
        guard isEnabled else { return }
        do {
            try startServing()
        } catch {
            NSLog("Browser extension unavailable: \(error.localizedDescription)")
        }
    }

    func enable() throws {
        try startServing()
        preferences.set(true, forKey: Self.enabledKey)
        isEnabled = true
    }

    func disable() {
        server?.stop()
        server = nil
        installer.uninstall()
        preferences.set(false, forKey: Self.enabledKey)
        isEnabled = false
    }

    private func startServing() throws {
        try installer.install()
        guard server == nil else { return }
        let server = BrowserRequestServer { [weak self] request in
            await self?.reply(to: request) ?? Data()
        }
        try server.start()
        self.server = server
    }

    private func reply(to request: Data) async -> Data {
        let reply: BrowserReply
        do {
            reply = await bridge.reply(to: try JSONDecoder().decode(BrowserRequest.self, from: request))
        } catch {
            reply = .failure("The extension sent a request this app doesn't understand.")
        }
        return (try? JSONEncoder().encode(reply)) ?? Data()
    }
}
