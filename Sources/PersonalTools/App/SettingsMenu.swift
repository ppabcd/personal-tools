import SwiftUI

struct SettingsMenu: View {
    @Binding var errorMessage: String?
    let onShowBrowserExtension: () -> Void

    @EnvironmentObject private var popoverController: PopoverController
    @EnvironmentObject private var appLock: AppLock

    var body: some View {
        Menu {
            Toggle("Require Touch ID", isOn: lockRequirementBinding)
            Button("Lock Now", action: appLock.lock)
                .disabled(appLock.isLocked || !appLock.requiresAuthentication)
            Divider()
            Button("Browser Extension…", action: onShowBrowserExtension)
            Toggle("Open at Login", isOn: launchAtLoginBinding)
            Text("Open with \(HotKeyShortcut.openPopover.displayText)")
            Divider()
            Button("Quit Personal Tools") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            Image(systemName: "gearshape")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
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
