import AppKit
import SwiftUI

@MainActor
final class PopoverController: NSObject, ObservableObject, NSPopoverDelegate {
    private static let copiedSymbol = "checkmark.circle.fill"
    private static let copiedFeedbackDuration: TimeInterval = 1.2

    /// Views render nothing while closed: no timers tick and no secrets stay in memory.
    @Published private(set) var isPresented = false
    @Published private(set) var presentationCount = 0

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()
    private let anchor = PopoverAnchor()

    override init() {
        super.init()
        configureStatusButton()
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
    }

    func showContent<Content: View>(_ content: Content) {
        popover.contentViewController = NSHostingController(rootView: content)
    }

    @objc func toggle() {
        if popover.isShown {
            dismiss()
        } else {
            present()
        }
    }

    /// Hiding the app hands focus back to the app the user came from, so ⌘V pastes there right away.
    func dismiss() {
        popover.performClose(nil)
        NSApp.hide(nil)
    }

    func showCopiedConfirmation() {
        statusItem.button?.image = NSImage(systemSymbolName: Self.copiedSymbol, accessibilityDescription: "Copied")
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.copiedFeedbackDuration) { [weak self] in
            self?.statusItem.button?.image = MenuBarIcon.keycap()
        }
    }

    /// A transient popover closes as soon as another window (an open panel, say) takes focus.
    func keepOpen(during action: () -> Void) {
        popover.behavior = .applicationDefined
        defer { popover.behavior = .transient }
        action()
        focusPopoverWindow()
    }

    /// Same as `keepOpen(during:)`, for system prompts (Touch ID, camera permission) that finish asynchronously.
    func keepOpen<Outcome>(whileAwaiting action: () async -> Outcome) async -> Outcome {
        popover.behavior = .applicationDefined
        defer { popover.behavior = .transient }
        let outcome = await action()
        focusPopoverWindow()
        return outcome
    }

    func popoverDidClose(_ notification: Notification) {
        isPresented = false
        anchor.remove()
    }

    private func present() {
        guard let button = statusItem.button, let anchorView = anchor.view(under: button) else { return }
        isPresented = true
        popover.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: .minY)
        excludeFromScreenCapture()
        focusPopoverWindow()
        presentationCount += 1
    }

    private func focusPopoverWindow() {
        NSApp.activate(ignoringOtherApps: true)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// Codes and secrets stay out of screenshots, screen recordings and screen sharing.
    private func excludeFromScreenCapture() {
        popover.contentViewController?.view.window?.sharingType = .none
    }

    private func configureStatusButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(toggle)
        button.image = MenuBarIcon.keycap()
    }
}

#if DEBUG
extension PopoverController {
    /// README screenshots only: views render their content without the popover on screen.
    func renderContentOffscreen() {
        isPresented = true
    }
}
#endif
