import AppKit
import Combine
import SwiftUI

@main
enum PersonalToolsApp {
    @MainActor
    static func main() {
        if NativeMessagingHost.isRequested(by: CommandLine.arguments) {
            NativeMessagingHost.relayUntilBrowserCloses()
        }
        let application = NSApplication.shared
        #if DEBUG
        if let folder = ScreenshotRenderer.requestedFolder(in: CommandLine.arguments) {
            let renderer = ScreenshotRenderer(folder: folder)
            application.delegate = renderer
            application.setActivationPolicy(.accessory)
            withExtendedLifetime(renderer) { application.run() }
            return
        }
        #endif
        let delegate = AppDelegate()
        application.delegate = delegate
        // Info.plist sets LSUIElement too; repeated so `swift run` also stays out of the Dock.
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var popoverController: PopoverController?
    private var openShortcut: GlobalHotKey?
    private var lockObservation: AnyCancellable?
    private let availability = ToolAvailability()

    func applicationDidFinishLaunching(_ notification: Notification) {
        StandardEditMenu.install()
        let popoverController = PopoverController()
        let appLock = AppLock(authenticator: DeviceOwnerAuthenticator())
        let backupService = BackupService(secrets: KeychainBackupSecrets(), makeStorage: { R2Client(credentials: $0) })
        let vault = BackingUpAccountVault(wrapped: KeychainAccountVault(), onSaved: backupService.scheduleBackup(of:))
        // Runs while the popover is closed and the app is locked: codes have to arrive as notifications.
        let notifier = CodeNotifier()
        let emailCodeFeed = EmailCodeFeed(vault: EmailRelayConfigVault(), notifier: notifier)
        let ledger = startFeed(emailCodeFeed)
        let relayUpdates = startRelayUpdates(for: emailCodeFeed)
        let accountStore = AccountStore(vault: vault)
        let browserIntegration = startBrowserIntegration(vault: vault, appLock: appLock, popover: popoverController)
        let cloudflareSetup = CloudflareSetupSession(feed: emailCodeFeed, backup: backupService, store: accountStore)
        lockObservation = appLock.$isLocked.filter { $0 }.sink { _ in cloudflareSetup.hideRecoveryKey() }
        popoverController.showContent(
            RootView(initialTool: Self.startingTool)
                .environmentObject(popoverController)
                .environmentObject(appLock)
                .environmentObject(accountStore)
                .environmentObject(backupService)
                .environmentObject(emailCodeFeed)
                .environmentObject(ledger)
                .environmentObject(availability)
                .environmentObject(cloudflareSetup)
                .environmentObject(browserIntegration)
                .environmentObject(relayUpdates)
                .environmentObject(startUpdates(announcingWith: notifier))
        )
        registerOpenShortcut(toggling: popoverController)
        self.popoverController = popoverController
    }

    private func startRelayUpdates(for feed: EmailCodeFeed) -> RelayAutoUpdater {
        let relayUpdates = RelayAutoUpdater(feed: feed)
        Task { await relayUpdates.updateIfNeeded() }
        return relayUpdates
    }

    /// A receipt simulation opens on the Money tab, so the 2FA tab doesn't read the Keychain.
    private static var startingTool: Tool {
        #if DEBUG
        if !ReceiptSimulation.requestedFiles(in: CommandLine.arguments).isEmpty { return .transactions }
        #endif
        return .twoFactor
    }

    /// Bank receipts are recorded as they arrive, also while the app is locked or the tab is closed.
    private func startFeed(_ feed: EmailCodeFeed) -> TransactionLedger {
        var vault: TransactionVault = EncryptedFileTransactionVault(file: EncryptedFileTransactionVault.standardFile)
        #if DEBUG
        let simulated = ReceiptSimulation.requestedFiles(in: CommandLine.arguments)
        if !simulated.isEmpty { vault = ReceiptSimulation.sandboxVault() }
        #endif
        let ledger = TransactionLedger(vault: vault)
        let availability = self.availability
        let inbox = TransactionInbox(ledger: ledger, isEnabled: { availability.isMoneyEnabled })
        feed.onTransactionDelivery = { inbox.receive($0, relay: $1) }
        #if DEBUG
        // A simulation stays off the relay: no Keychain prompt, no competing with the installed app.
        guard simulated.isEmpty else {
            ReceiptSimulation.deliver(simulated, to: ledger)
            return ledger
        }
        #endif
        feed.start()
        return ledger
    }

    private func startBrowserIntegration(vault: AccountVault, appLock: AppLock, popover: PopoverController) -> BrowserIntegration {
        let integration = BrowserIntegration(bridge: browserBridge(vault: vault, appLock: appLock, popover: popover))
        integration.resumeIfEnabled()
        return integration
    }

    /// Copies through the same concealed, self-clearing clipboard as the popover does.
    private func browserBridge(vault: AccountVault, appLock: AppLock, popover: PopoverController) -> BrowserBridge {
        BrowserBridge(
            vault: vault,
            ensureUnlocked: { site in
                appLock.relockIfIdle()
                await appLock.unlock(reason: "copy a 2FA code for \(site), asked by the browser extension")
                return !appLock.isLocked
            },
            copyCode: { code in
                SensitiveClipboard.copy(code)
                popover.showCopiedConfirmation()
            }
        )
    }

    /// Offers new releases through a notification and the settings menu; installs only on request.
    private func startUpdates(announcingWith notifier: CodeNotifier) -> AppUpdater {
        let updater = AppUpdater()
        updater.onFound = { notifier.announceUpdate(to: $0.version.description) }
        notifier.onInstallUpdate = { [weak updater] in updater?.installAvailable() }
        updater.startChecking()
        return updater
    }

    private func registerOpenShortcut(toggling popoverController: PopoverController) {
        do {
            openShortcut = try GlobalHotKey(shortcut: .openPopover) { popoverController.toggle() }
        } catch {
            NSLog("Global shortcut unavailable, use the menu bar icon instead: \(error.localizedDescription)")
        }
    }
}
