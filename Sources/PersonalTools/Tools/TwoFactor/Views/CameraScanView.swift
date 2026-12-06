import AVFoundation
import SwiftUI

struct CameraScanView: View {
    private enum Problem {
        case accessDenied
        case failed(String)
    }

    private static let privacySettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
    )

    let statusText: String
    let onPayload: (String) -> Void
    let onDone: () -> Void

    @EnvironmentObject private var popoverController: PopoverController
    @State private var scanner: CameraQRScanner?
    @State private var problem: Problem?
    @State private var seenPayloads: Set<String> = []

    var body: some View {
        VStack(spacing: 10) {
            preview
            Text(statusText)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            HStack {
                Spacer()
                Button("Done", action: onDone)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .task { await startScanning() }
        .onDisappear { scanner?.stop() }
    }

    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.85))
            if let scanner {
                CameraPreview(session: scanner.session)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            if let problem {
                problemMessage(problem)
            }
        }
        .frame(height: 220)
    }

    @ViewBuilder
    private func problemMessage(_ problem: Problem) -> some View {
        switch problem {
        case .accessDenied:
            VStack(spacing: 8) {
                Text("Camera access is off for Personal Tools.").foregroundStyle(.white)
                Button("Open Privacy Settings", action: openPrivacySettings)
            }
        case .failed(let message):
            Text(message).foregroundStyle(.white).multilineTextAlignment(.center).padding()
        }
    }

    private func startScanning() async {
        let isGranted = await popoverController.keepOpen(whileAwaiting: CameraAccess.requestPermission)
        guard isGranted else { return problem = .accessDenied }
        let newScanner = CameraQRScanner(onPayload: receive)
        do {
            try newScanner.start()
            scanner = newScanner
        } catch {
            problem = .failed(error.localizedDescription)
        }
    }

    /// The same QR shows up in every frame while it is in view; act on it once.
    private func receive(_ payload: String) {
        guard seenPayloads.insert(payload).inserted else { return }
        onPayload(payload)
    }

    private func openPrivacySettings() {
        guard let url = Self.privacySettingsURL else { return }
        NSWorkspace.shared.open(url)
    }
}

private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let previewLayer = AVCaptureVideoPreviewLayer(session: session)
        previewLayer.videoGravity = .resizeAspectFill
        // Assigning the layer before `wantsLayer` makes this a layer-hosting view that shows it as-is.
        view.layer = previewLayer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
