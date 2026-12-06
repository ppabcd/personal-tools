import Foundation

/// RFC 4648 Base32 without padding, the encoding authenticator secrets are shared in.
enum Base32 {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
    private static let bitsPerSymbol = 5
    private static let bitsPerByte = 8
    private static let ignoredCharacters: Set<Character> = [" ", "-", "=", "\n", "\t"]

    static func decode(_ encoded: String) -> Data? {
        let symbols = encoded.uppercased().filter { !ignoredCharacters.contains($0) }
        guard !symbols.isEmpty else { return nil }
        var regrouper = BitRegrouper(outputWidth: bitsPerByte)
        for symbol in symbols {
            guard let value = alphabet.firstIndex(of: symbol) else { return nil }
            regrouper.append(UInt32(value), bitCount: bitsPerSymbol)
        }
        return Data(regrouper.chunks.map { UInt8($0) })
    }

    static func encode(_ bytes: Data) -> String {
        var regrouper = BitRegrouper(outputWidth: bitsPerSymbol)
        for byte in bytes {
            regrouper.append(UInt32(byte), bitCount: bitsPerByte)
        }
        regrouper.flushRemainder()
        return String(regrouper.chunks.map { alphabet[Int($0)] })
    }
}

/// Re-slices a stream of fixed-width values into chunks of another width (5-bit symbols <-> bytes).
private struct BitRegrouper {
    let outputWidth: Int
    private(set) var chunks: [UInt32] = []
    private var buffer: UInt32 = 0
    private var pendingBitCount = 0

    init(outputWidth: Int) {
        self.outputWidth = outputWidth
    }

    mutating func append(_ value: UInt32, bitCount: Int) {
        buffer = (buffer << UInt32(bitCount)) | value
        pendingBitCount += bitCount
        while pendingBitCount >= outputWidth {
            pendingBitCount -= outputWidth
            chunks.append((buffer >> UInt32(pendingBitCount)) & outputMask)
        }
    }

    mutating func flushRemainder() {
        guard pendingBitCount > 0 else { return }
        chunks.append((buffer << UInt32(outputWidth - pendingBitCount)) & outputMask)
        pendingBitCount = 0
    }

    private var outputMask: UInt32 { (1 << UInt32(outputWidth)) - 1 }
}
