import AppKit

enum SensitiveClipboard {
    private static let clearDelay: TimeInterval = 30
    /// nspasteboard.org conventions: clipboard managers hide (concealed) and never record (transient)
    /// items that carry these types.
    private static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    @MainActor
    static func copy(_ secretText: String) {
        let pasteboard = NSPasteboard.general
        // Keeps the code off Universal Clipboard, so it never reaches the owner's other devices.
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        pasteboard.setString(secretText, forType: .string)
        pasteboard.setString("", forType: concealedType)
        pasteboard.setString("", forType: transientType)
        scheduleClear(of: pasteboard, ifUnchangedSince: pasteboard.changeCount)
    }

    @MainActor
    private static func scheduleClear(of pasteboard: NSPasteboard, ifUnchangedSince changeCount: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + clearDelay) {
            guard pasteboard.changeCount == changeCount else { return }
            pasteboard.clearContents()
        }
    }
}
