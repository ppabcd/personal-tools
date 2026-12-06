// Draws the app icon (a keyboard keycap with a keyhole: the ⌥⌘2 shortcut and the lock in one shape)
// and writes Resources/AppIcon.icns plus the browser extension's icons.
// Usage: swift tools/make_icons.swift        (run from the repository root; needs iconutil)
import AppKit

/// The design is drawn on Apple's 1024 px icon grid: an 824 px tile with a 100 px margin.
enum IconArtwork {
    static let grid: CGFloat = 1024
    static let tile = CGRect(x: 100, y: 100, width: 824, height: 824)

    static let yellow = color(0xFDE047)
    static let deeperYellow = color(0xFACC15)
    static let ink = color(0x1C1917)
    static let raisedInk = color(0x2E2A27)

    /// `fullBleed` fills the whole image with the tile (browser toolbars add no margin of their own).
    static func draw(pixels: Int, fullBleed: Bool) -> NSBitmapImageRep {
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let source = fullBleed ? tile : CGRect(x: 0, y: 0, width: grid, height: grid)
        let scale = CGFloat(pixels) / source.width
        let transform = NSAffineTransform()
        transform.scale(by: scale)
        transform.translateX(by: -source.minX, yBy: -source.minY)
        transform.concat()
        drawTile(shadowScale: fullBleed ? 0 : scale)
        drawKeycap(shadowScale: scale)
        NSGraphicsContext.restoreGraphicsState()
        return bitmap
    }

    private static func drawTile(shadowScale: CGFloat) {
        let outline = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
        if shadowScale > 0 {
            withShadow(blur: 28 * shadowScale, drop: 12 * shadowScale, opacity: 0.3) {
                deeperYellow.setFill()
                outline.fill()
            }
        }
        NSGradient(starting: yellow, ending: deeperYellow)?.draw(in: outline, angle: -90)
    }

    private static func drawKeycap(shadowScale: CGFloat) {
        let base = CGRect(x: 232, y: 214, width: 560, height: 560)
        withShadow(blur: 30 * shadowScale, drop: 14 * shadowScale, opacity: 0.25) {
            ink.setFill()
            NSBezierPath(roundedRect: base, xRadius: 110, yRadius: 110).fill()
        }
        let face = base.insetBy(dx: 58, dy: 58).offsetBy(dx: 0, dy: 22)
        NSGradient(starting: raisedInk, ending: ink)?.draw(in: NSBezierPath(roundedRect: face, xRadius: 78, yRadius: 78), angle: -90)
        drawKeyhole(center: CGPoint(x: 512, y: 470))
    }

    private static func drawKeyhole(center: CGPoint) {
        yellow.setFill()
        NSBezierPath(ovalIn: CGRect(x: center.x - 62, y: center.y + 16, width: 124, height: 124)).fill()
        let slot = NSBezierPath()
        slot.move(to: CGPoint(x: center.x - 34, y: center.y + 50))
        slot.line(to: CGPoint(x: center.x + 34, y: center.y + 50))
        slot.line(to: CGPoint(x: center.x + 58, y: center.y - 98))
        slot.line(to: CGPoint(x: center.x - 58, y: center.y - 98))
        slot.close()
        slot.fill()
    }

    private static func withShadow(blur: CGFloat, drop: CGFloat, opacity: CGFloat, draw: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(opacity)
        shadow.shadowBlurRadius = blur
        shadow.shadowOffset = NSSize(width: 0, height: -drop)
        shadow.set()
        draw()
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func color(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

func writePNG(_ bitmap: NSBitmapImageRep, to path: String) throws {
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let iconset = NSTemporaryDirectory() + "AppIcon.iconset"
try? FileManager.default.removeItem(atPath: iconset)
try FileManager.default.createDirectory(atPath: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try writePNG(IconArtwork.draw(pixels: points, fullBleed: false), to: "\(iconset)/icon_\(points)x\(points).png")
    try writePNG(IconArtwork.draw(pixels: points * 2, fullBleed: false), to: "\(iconset)/icon_\(points)x\(points)@2x.png")
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset, "-o", "Resources/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { fatalError("iconutil failed") }

try FileManager.default.createDirectory(atPath: "extension/icons", withIntermediateDirectories: true)
for pixels in [16, 32, 48, 128] {
    try writePNG(IconArtwork.draw(pixels: pixels, fullBleed: true), to: "extension/icons/icon-\(pixels).png")
}
try writePNG(IconArtwork.draw(pixels: 512, fullBleed: false), to: "docs/icon.png")
print("Wrote Resources/AppIcon.icns, extension/icons/ and docs/icon.png")
exit(0)
