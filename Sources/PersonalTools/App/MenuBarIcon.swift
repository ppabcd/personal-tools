import AppKit

/// The app icon's keycap-with-keyhole, as a template image so macOS tints it for a light or dark menu bar.
enum MenuBarIcon {
    private static let size = NSSize(width: 18, height: 18)
    private static let lineWidth: CGFloat = 1.5

    static func keycap() -> NSImage {
        let image = NSImage(size: size, flipped: false) { bounds in
            drawKeycapOutline(in: bounds)
            drawKeyhole(centeredIn: bounds)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Personal Tools"
        return image
    }

    private static func drawKeycapOutline(in bounds: NSRect) {
        let outer = bounds.insetBy(dx: 1.5, dy: 1.5)
        let outline = NSBezierPath(roundedRect: outer, xRadius: 4.5, yRadius: 4.5)
        outline.lineWidth = lineWidth
        NSColor.black.setStroke()
        outline.stroke()
    }

    private static func drawKeyhole(centeredIn bounds: NSRect) {
        let center = NSPoint(x: bounds.midX, y: bounds.midY + 0.5)
        NSColor.black.setFill()
        NSBezierPath(ovalIn: NSRect(x: center.x - 2.1, y: center.y + 0.2, width: 4.2, height: 4.2)).fill()
        let slot = NSBezierPath()
        slot.move(to: NSPoint(x: center.x - 1.1, y: center.y + 1))
        slot.line(to: NSPoint(x: center.x + 1.1, y: center.y + 1))
        slot.line(to: NSPoint(x: center.x + 1.8, y: center.y - 4))
        slot.line(to: NSPoint(x: center.x - 1.8, y: center.y - 4))
        slot.close()
        slot.fill()
    }
}
