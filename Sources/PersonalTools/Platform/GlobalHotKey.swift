import Carbon.HIToolbox
import Foundation

struct HotKeyShortcut {
    let keyCode: UInt32
    let modifiers: UInt32
    let displayText: String

    static let openPopover = HotKeyShortcut(
        keyCode: UInt32(kVK_ANSI_2),
        modifiers: UInt32(cmdKey | optionKey),
        displayText: "⌥⌘2"
    )
}

struct HotKeyRegistrationError: LocalizedError {
    let status: OSStatus
    var errorDescription: String? { "Hot key registration failed (OSStatus \(status))." }
}

/// Carbon hot keys work system-wide without the Accessibility permission an event tap would need.
@MainActor
final class GlobalHotKey {
    private static let signature = OSType(0x5054_4F4C) // "PTOL"

    private var hotKeyReference: EventHotKeyRef?
    private var handlerReference: EventHandlerRef?
    private let onPress: @MainActor () -> Void

    init(shortcut: HotKeyShortcut, onPress: @escaping @MainActor () -> Void) throws {
        self.onPress = onPress
        try installPressHandler()
        try register(shortcut)
    }

    deinit {
        if let hotKeyReference { UnregisterEventHotKey(hotKeyReference) }
        if let handlerReference { RemoveEventHandler(handlerReference) }
    }

    private func installPressHandler() throws {
        var pressedEvent = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let context = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hotKey.onPress() }
            return noErr
        }, 1, &pressedEvent, context, &handlerReference)
        guard status == noErr else { throw HotKeyRegistrationError(status: status) }
    }

    private func register(_ shortcut: HotKeyShortcut) throws {
        let identifier = EventHotKeyID(signature: Self.signature, id: 1)
        let status = RegisterEventHotKey(
            shortcut.keyCode, shortcut.modifiers, identifier,
            GetApplicationEventTarget(), 0, &hotKeyReference
        )
        guard status == noErr else { throw HotKeyRegistrationError(status: status) }
    }
}
