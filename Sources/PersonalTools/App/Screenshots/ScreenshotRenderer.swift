#if DEBUG
import AppKit
import SwiftUI

/// Renders the README screenshots: `PersonalTools --render-screenshots <folder>` (debug builds only;
/// see tools/render_screenshots.sh). Every view gets sample data held in memory, so nothing is read
/// from the Keychain and nothing real can end up in a picture. The popover stays excluded from
/// screen capture: views are drawn straight into an image instead of being captured from the screen.
@MainActor
final class ScreenshotRenderer: NSObject, NSApplicationDelegate {
    private struct Scene {
        let name: String
        let tool: Tool
        var devToolboxInput = ""
    }

    private static let flag = "--render-screenshots"
    private static let preferencesSuite = "id.rezajuliandri.personaltools.screenshot-samples"
    private static let panelSize = CGSize(width: 340, height: 460)

    private let folder: URL

    static func requestedFolder(in arguments: [String]) -> URL? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
    }

    init(folder: URL) {
        self.folder = folder
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task {
            do {
                try await renderAllScenes()
            } catch {
                FileHandle.standardError.write(Data("Rendering failed: \(error.localizedDescription)\n".utf8))
                exit(1)
            }
            NSApp.terminate(nil)
        }
    }

    private func renderAllScenes() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let preferences = try samplePreferences()
        defer { preferences.removePersistentDomain(forName: Self.preferencesSuite) }
        let scenes = [
            Scene(name: "two-factor", tool: .twoFactor),
            Scene(name: "email-codes", tool: .emailCodes),
            Scene(name: "transactions", tool: .transactions),
            Scene(name: "dev-toolbox", tool: .devToolbox, devToolboxInput: ScreenshotSamples.jwt(now: .now)),
        ]
        for scene in scenes {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                try await waitUntilCodesAreFresh()
                let view = sampleRootView(for: scene, preferences: preferences)
                let image = try await ScreenshotCanvas.framedImage(of: view, size: Self.panelSize, appearance: appearance)
                let suffix = appearance == .darkAqua ? "dark" : "light"
                try image.write(to: folder.appendingPathComponent("\(scene.name)-\(suffix).png"))
                print("Wrote \(scene.name)-\(suffix).png")
            }
        }
    }

    /// Codes about to expire turn red; a picture should show the everyday state instead.
    private func waitUntilCodesAreFresh() async throws {
        let period = 30
        let secondsRemaining = period - Int(Date.now.timeIntervalSince1970) % period
        guard secondsRemaining < 15 else { return }
        try await Task.sleep(for: .seconds(secondsRemaining + 1))
    }

    /// A throwaway preferences domain: a backup "happened" two minutes ago.
    private func samplePreferences() throws -> UserDefaults {
        guard let preferences = UserDefaults(suiteName: Self.preferencesSuite) else {
            throw CocoaError(.featureUnsupported)
        }
        preferences.set(Date.now.addingTimeInterval(-120), forKey: "lastBackupAt")
        return preferences
    }

    private func sampleRootView(for scene: Scene, preferences: UserDefaults) -> some View {
        let popover = PopoverController()
        popover.renderContentOffscreen()
        let vault = SampleAccountVault(accounts: ScreenshotSamples.accounts)
        let store = AccountStore(vault: vault)
        let backup = BackupService(secrets: SampleBackupSecrets(), makeStorage: { _ in OfflineBackupStorage() }, preferences: preferences)
        let feed = EmailCodeFeed(vault: EmailRelayConfigVault(), notifier: CodeNotifier())
        feed.showSampleCodes(ScreenshotSamples.emailCodes(now: .now), relayAddress: ScreenshotSamples.relayAddress)
        let bridge = BrowserBridge(vault: vault, ensureUnlocked: { _ in false }, copyCode: { _ in })
        return RootView(initialTool: scene.tool, devToolboxInput: scene.devToolboxInput)
            .environmentObject(popover)
            .environmentObject(AppLock(authenticator: DeviceOwnerAuthenticator(), requirement: SampleLockOff()))
            .environmentObject(store)
            .environmentObject(backup)
            .environmentObject(feed)
            .environmentObject(sampleLedger())
            .environmentObject(ToolAvailability(preferences: preferences))
            .environmentObject(CloudflareSetupSession(feed: feed, backup: backup, store: store))
            .environmentObject(RelayAutoUpdater(feed: feed))
            .environmentObject(BrowserIntegration(bridge: bridge, preferences: preferences))
            .environmentObject(AppUpdater(preferences: preferences))
            .environment(\.locale, Locale(identifier: "en_US"))
    }
}

extension ScreenshotRenderer {
    /// The masked blu fixtures, read by the real templates into a throwaway ledger.
    fileprivate func sampleLedger() -> TransactionLedger {
        let ledger = TransactionLedger(vault: ReceiptSimulation.sandboxVault())
        let fixtures = TemplateLibrary.bundledFolder?.appending(path: "id/blu/fixtures")
        let files = fixtures.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        ReceiptSimulation.deliver(files.filter { $0.lastPathComponent.hasSuffix(".receipt.json") }, to: ledger)
        ledger.reload()
        if let transfer = ledger.entries.first(where: { $0.transaction?.kind == .transferOut }) {
            try? ledger.markOwnTransfer(transfer, toBank: nil)
        }
        return ledger
    }
}

/// Screenshots show the unlocked app without touching the real lock choice in the Keychain.
private struct SampleLockOff: LockRequirementStore {
    func isLockRequired() -> Bool { false }
    func setLockRequired(_ isRequired: Bool) throws {}
}
#endif
