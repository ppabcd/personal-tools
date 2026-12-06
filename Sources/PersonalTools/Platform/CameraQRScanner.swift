import AVFoundation
import CoreImage

enum CameraAccess {
    static func requestPermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return true
        case .notDetermined: return await AVCaptureDevice.requestAccess(for: .video)
        default: return false
        }
    }
}

enum CameraScannerError: LocalizedError {
    case noCamera
    case cameraUnavailable

    var errorDescription: String? {
        switch self {
        case .noCamera: "No camera found. Connect one, or use an iPhone as a Continuity Camera."
        case .cameraUnavailable: "The camera is busy or unavailable."
        }
    }
}

/// Frames are inspected in memory and dropped; nothing from the camera is ever written to disk.
final class CameraQRScanner: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private static let scanInterval: TimeInterval = 0.2

    let session = AVCaptureSession()

    private let frameQueue = DispatchQueue(label: "id.rezajuliandri.personaltools.camera-frames")
    private let reader = QRCodeReader()
    private let onPayload: @MainActor (String) -> Void
    /// Only touched on `frameQueue`.
    private var lastScan = Date.distantPast

    init(onPayload: @escaping @MainActor (String) -> Void) {
        self.onPayload = onPayload
        super.init()
    }

    func start() throws {
        try connectCamera()
        frameQueue.async { [session] in session.startRunning() }
    }

    func stop() {
        frameQueue.async { [session] in session.stopRunning() }
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard isTimeToScan(), let frame = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let payloads = reader.payloads(in: CIImage(cvPixelBuffer: frame))
        guard !payloads.isEmpty else { return }
        Task { @MainActor [onPayload] in payloads.forEach(onPayload) }
    }

    private func connectCamera() throws {
        guard session.inputs.isEmpty else { return }
        guard let camera = AVCaptureDevice.default(for: .video) else { throw CameraScannerError.noCamera }
        let input = try AVCaptureDeviceInput(device: camera)
        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: frameQueue)
        guard session.canAddInput(input), session.canAddOutput(output) else {
            throw CameraScannerError.cameraUnavailable
        }
        session.addInput(input)
        session.addOutput(output)
    }

    private func isTimeToScan() -> Bool {
        let now = Date()
        guard now.timeIntervalSince(lastScan) >= Self.scanInterval else { return false }
        lastScan = now
        return true
    }
}
