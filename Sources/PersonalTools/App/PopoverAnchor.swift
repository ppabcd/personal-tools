import AppKit

/// An invisible window under the menu bar icon that the popover hangs from. Hanging it from the
/// status button itself breaks when the menu bar hides (a full-screen app, auto-hide): the button
/// slides above the screen and takes the popover's top, tabs included, with it.
@MainActor
final class PopoverAnchor {
    private let window: NSWindow

    init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1), styleMask: .borderless, backing: .buffered, defer: true)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.level = .statusBar
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.isReleasedWhenClosed = false
    }

    /// Places the anchor below the icon, never higher than where a visible menu bar would end.
    func view(under button: NSStatusBarButton) -> NSView? {
        guard let buttonWindow = button.window, let screen = buttonWindow.screen ?? NSScreen.main else { return nil }
        let buttonFrame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let lowestTop = screen.frame.maxY - NSStatusBar.system.thickness
        let top = min(buttonFrame.minY, lowestTop)
        window.setFrame(NSRect(x: buttonFrame.minX, y: top - 1, width: buttonFrame.width, height: 1), display: false)
        window.orderFrontRegardless()
        return window.contentView
    }

    func remove() {
        window.orderOut(nil)
    }
}
