import SwiftUI
import UniformTypeIdentifiers

/// Gets a QR from the camera, a drop, the clipboard or an open panel. Images are only read in memory, never saved.
struct QRImportZone: View {
    let onImageReady: (NSImage) -> Void
    let onFailure: (String) -> Void
    let onScanWithCamera: () -> Void

    @EnvironmentObject private var popoverController: PopoverController
    @State private var isDropTargeted = false

    var body: some View {
        VStack(spacing: 8) {
            Button(action: onScanWithCamera) {
                Label("Scan with Camera", systemImage: "camera.viewfinder")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Text("…or drop a QR image here")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack {
                Button("Paste QR from Clipboard", action: importClipboardImage)
                Button("Choose Image…", action: chooseImageFile)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(dropOutline)
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted, perform: importDroppedItems)
    }

    private var dropOutline: some View {
        RoundedRectangle(cornerRadius: 10)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5]))
            .foregroundStyle(isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.4))
    }

    private func importClipboardImage() {
        let images = NSPasteboard.general.readObjects(forClasses: [NSImage.self], options: nil)
        guard let image = images?.first as? NSImage else {
            return onFailure("Clipboard has no image. Screenshot the QR with ⌃⇧⌘4 first.")
        }
        onImageReady(image)
    }

    private func chooseImageFile() {
        popoverController.keepOpen {
            guard let url = pickImageURL() else { return }
            deliverImage(at: url)
        }
    }

    private func pickImageURL() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func deliverImage(at url: URL?) {
        // Only files: a URL dropped from a browser would otherwise be fetched over the network here.
        guard let url, url.isFileURL, let image = NSImage(contentsOf: url) else { return onFailure("Couldn't open that image.") }
        onImageReady(image)
    }

    private func deliverImage(_ image: NSImage?) {
        guard let image else { return onFailure("Couldn't read the dropped image.") }
        onImageReady(image)
    }

    private func loadDroppedImage(from provider: NSItemProvider) {
        _ = provider.loadObject(ofClass: NSImage.self) { image, _ in
            DispatchQueue.main.async { deliverImage(image as? NSImage) }
        }
    }

    private func importDroppedItems(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.canLoadObject(ofClass: URL.self) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                // An image dragged from a browser offers its web address too: use the image itself.
                guard url?.isFileURL == false, provider.canLoadObject(ofClass: NSImage.self) else {
                    return DispatchQueue.main.async { deliverImage(at: url) }
                }
                loadDroppedImage(from: provider)
            }
            return true
        }
        guard provider.canLoadObject(ofClass: NSImage.self) else { return false }
        loadDroppedImage(from: provider)
        return true
    }
}
