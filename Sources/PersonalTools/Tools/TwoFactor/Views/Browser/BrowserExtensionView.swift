import SwiftUI

/// Turn the browser extension on, and the few clicks it takes to load it into Chrome.
struct BrowserExtensionView: View {
    private static let chromeBundleID = "com.google.Chrome"
    private static let extensionsPage = URL(string: "chrome://extensions")

    let onClose: () -> Void

    @EnvironmentObject private var integration: BrowserIntegration
    @State private var failure: String?
    @State private var didCopyPath = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Browser Extension").font(.headline)
                    Spacer()
                    Button("Done", action: onClose).keyboardShortcut(.cancelAction)
                }
                Text("Click the extension on a site and the code for that site is copied. With several "
                     + "matching accounts you pick one. Codes never enter the browser: this app copies them.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle("Allow the browser extension", isOn: enabledBinding)
                if integration.isEnabled { loadSteps }
                if let failure { ErrorBanner(message: failure) }
            }
            .padding(12)
        }
    }

    private var loadSteps: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Load it into Chrome once").font(.subheadline.weight(.semibold))
            step(1, "Open the extensions page and turn on Developer mode (top right).")
            Button("Open chrome://extensions", action: openExtensionsPage).controlSize(.small)
            step(2, "Click “Load unpacked”, press ⌘⇧G, paste the folder path and choose Select.")
            HStack {
                Button(didCopyPath ? "Copied" : "Copy Folder Path", action: copyFolderPath)
                Button("Show in Finder", action: revealFolder)
            }
            .controlSize(.small)
            step(3, "Pin “Personal Tools 2FA” from the puzzle menu. Shortcut: ⌘⇧2.")
            Text("Extension ID: \(BrowserExtensionInstaller.extensionID)")
                .font(.caption2.monospaced()).foregroundStyle(.tertiary).textSelection(.enabled)
        }
    }

    private func step(_ number: Int, _ text: String) -> some View {
        Text("\(number). \(text)").font(.callout).fixedSize(horizontal: false, vertical: true)
    }

    private var enabledBinding: Binding<Bool> {
        Binding(get: { integration.isEnabled }, set: changeEnabled)
    }

    private func changeEnabled(to isOn: Bool) {
        do {
            try isOn ? integration.enable() : integration.disable()
            failure = nil
        } catch {
            failure = "Couldn't set up the extension: \(error.localizedDescription)"
        }
    }

    private func openExtensionsPage() {
        guard let page = Self.extensionsPage,
              let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.chromeBundleID)
        else { return failure = "Google Chrome isn't installed." }
        NSWorkspace.shared.open([page], withApplicationAt: chrome, configuration: NSWorkspace.OpenConfiguration())
    }

    /// A folder path isn't secret, so the regular clipboard is fine.
    private func copyFolderPath() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(integration.installer.extensionFolder.path, forType: .string)
        didCopyPath = true
    }

    private func revealFolder() {
        NSWorkspace.shared.activateFileViewerSelecting([integration.installer.extensionFolder])
    }
}
