import AppKit

/// AppKit routes ⌘A, ⌘C, ⌘V, ⌘X and ⌘Z to text fields through the main menu's key equivalents.
/// A menu bar app has no main menu, so it installs one: never visible (no menu bar), only its shortcuts.
enum StandardEditMenu {
    @MainActor
    static func install() {
        let mainMenu = NSMenu()
        mainMenu.addItem(NSMenuItem()) // AppKit always treats the first item as the app menu
        mainMenu.addItem(editMenuItem())
        NSApp.mainMenu = mainMenu
    }

    @MainActor
    private static func editMenuItem() -> NSMenuItem {
        let menu = NSMenu(title: "Edit")
        menu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        menu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
            .keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(.separator())
        menu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        menu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        menu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem()
        editItem.submenu = menu
        return editItem
    }
}
