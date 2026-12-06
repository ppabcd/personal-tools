#if DEBUG
import AppKit
import SwiftUI

/// Draws a SwiftUI view at 2x into a PNG, as a rounded panel with a soft shadow on a clear background,
/// the way the popover looks under the menu bar.
@MainActor
enum ScreenshotCanvas {
    private static let scale: CGFloat = 2
    private static let margin: CGFloat = 36
    private static let cornerRadius: CGFloat = 12
    private static let settleTime = Duration.milliseconds(900)

    struct PNGImage {
        let bitmap: NSBitmapImageRep

        func write(to file: URL) throws {
            guard let encoded = bitmap.representation(using: .png, properties: [:]) else {
                throw CocoaError(.fileWriteUnknown)
            }
            try encoded.write(to: file, options: .atomic)
        }
    }

    static func framedImage(of view: some View, size: CGSize, appearance: NSAppearance.Name) async throws -> PNGImage {
        let panel = try await panelBitmap(of: view, size: size, appearance: appearance)
        let canvasSize = CGSize(width: size.width + margin * 2, height: size.height + margin * 2)
        let canvas = try bitmap(size: canvasSize)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: canvas)
        let panelFrame = CGRect(origin: CGPoint(x: margin, y: margin), size: size)
        drawShadow(behind: panelFrame)
        let outline = NSBezierPath(roundedRect: panelFrame, xRadius: cornerRadius, yRadius: cornerRadius)
        outline.addClip()
        // The hosting view draws no background of its own; the popover's comes from the window.
        NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.setFill()
            outline.fill()
        }
        panel.draw(in: panelFrame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        return PNGImage(bitmap: canvas)
    }

    /// The view lives in an off-screen window for a moment so `onAppear`, timers and layout all run.
    private static func panelBitmap(of view: some View, size: CGSize, appearance: NSAppearance.Name) async throws -> NSBitmapImageRep {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = hosting
        window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        try await Task.sleep(for: settleTime)
        hosting.layoutSubtreeIfNeeded()
        let panel = try bitmap(size: size)
        hosting.cacheDisplay(in: hosting.bounds, to: panel)
        return panel
    }

    private static func drawShadow(behind frame: CGRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
        shadow.shadowBlurRadius = 24
        shadow.shadowOffset = NSSize(width: 0, height: -8)
        shadow.set()
        NSColor.black.setFill()
        NSBezierPath(roundedRect: frame, xRadius: cornerRadius, yRadius: cornerRadius).fill()
    }

    private static func bitmap(size: CGSize) throws -> NSBitmapImageRep {
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { throw CocoaError(.featureUnsupported) }
        bitmap.size = size
        return bitmap
    }
}
#endif
