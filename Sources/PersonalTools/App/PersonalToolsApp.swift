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
        let browserIntegration = BrowserIntegration(bridge: browserBridge(vault: vault, appLock: appLock, popover: popoverController))
        browserIntegration.resumeIfEnabled()
        let cloudflareSetup = CloudflareSetupSession(feed: emailCodeFeed, backup: backupService, store: accountStore)
        lockObservation = appLock.$isLocked.filter { $0 }.sink { _ in cloudflareSetup.hideRecoveryKey() }
        popoverController.showContent(
            RootView()
                .environmentObject(popoverController)
                .environmentObject(appLock)
                .environmentObject(accountStore)
                .environmentObject(backupService)
                .environmentObject(emailCodeFeed)
                .environmentObject(ledger)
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

    /// Bank receipts are recorded as they arrive, also while the app is locked or the tab is closed.
    private func startFeed(_ feed: EmailCodeFeed) -> TransactionLedger {
        let ledger = TransactionLedger(vault: EncryptedFileTransactionVault(file: EncryptedFileTransactionVault.standardFile))
        let inbox = TransactionInbox(ledger: ledger)
        feed.onTransactionDelivery = { inbox.receive($0, relay: $1) }
        feed.start()
        #if DEBUG
        ReceiptSimulation.deliver(ReceiptSimulation.requestedFiles(in: CommandLine.arguments), to: ledger)
        #endif
        return ledger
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
