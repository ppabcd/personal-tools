import AppKit
import CoreImage

struct QRCodeReader {
    private let detector = CIDetector(
        ofType: CIDetectorTypeQRCode,
        context: nil,
        options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
    )

    func payloads(in image: NSImage) -> [String] {
        guard let tiff = image.tiffRepresentation, let scannable = CIImage(data: tiff) else { return [] }
        return payloads(in: scannable)
    }

    func payloads(in image: CIImage) -> [String] {
        let features = detector?.features(in: image) ?? []
        return features.compactMap { ($0 as? CIQRCodeFeature)?.messageString }
    }
}
