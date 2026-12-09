import SwiftUI

struct SettingsMenu: View {
    @Binding var errorMessage: String?
    let onShowBrowserExtension: () -> Void

    @EnvironmentObject private var popoverController: PopoverController
    @EnvironmentObject private var appLock: AppLock
    @EnvironmentObject private var updater: AppUpdater
    @EnvironmentObject private var availability: ToolAvailability

    var body: some View {
        Menu {
            Toggle("Require Touch ID", isOn: lockRequirementBinding)
            Button("Lock Now", action: appLock.lock)
                .disabled(appLock.isLocked || !appLock.requiresAuthentication)
            Divider()
            Button("Browser Extension…", action: onShowBrowserExtension)
            Toggle("Money Tab", isOn: $availability.isMoneyEnabled)
            Toggle("Open at Login", isOn: launchAtLoginBinding)
            Text("Open with \(HotKeyShortcut.openPopover.displayText)")
            Divider()
            updateItems
            Button("Quit Personal Tools") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            Image(systemName: "gearshape")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    @ViewBuilder
    private var updateItems: some View {
        if let release = updater.available {
            Button(updater.status == .installing ? "Installing \(release.version)…" : "Install Update \(release.version)",
                   action: updater.installAvailable)
                .disabled(updater.status == .installing)
            Button("What's New in \(release.version)", action: updater.openReleaseNotes)
        } else {
            Button("Check for Updates") { Task { await updater.checkNow() } }
        }
        if case .failed(let message) = updater.status { Text(message) }
        Divider()
    }

    private var lockRequirementBinding: Binding<Bool> {
        Binding(get: { appLock.requiresAuthentication }, set: changeLockRequirement)
    }

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(get: { LaunchAtLogin.isEnabled }, set: changeLaunchAtLogin)
    }

    private func changeLockRequirement(to shouldRequire: Bool) {
        guard !shouldRequire else { return appLock.requireAuthentication() }
        Task {
            await popoverController.keepOpen(whileAwaiting: { await appLock.stopRequiringAuthentication() })
        }
    }

    private func changeLaunchAtLogin(to shouldLaunch: Bool) {
        do {
            try shouldLaunch ? LaunchAtLogin.enable() : LaunchAtLogin.disable()
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't change Open at Login: \(error.localizedDescription)"
        }
    }
}
