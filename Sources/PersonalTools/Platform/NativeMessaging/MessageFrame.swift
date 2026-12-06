import Foundation

enum MessageFrameError: LocalizedError, Equatable {
    case tooLarge
    case truncated

    var errorDescription: String? {
        switch self {
        case .tooLarge: "Message is too large."
        case .truncated: "Message ended early."
        }
    }
}

/// Chrome's native messaging framing: a 32-bit little-endian length, then that many bytes of JSON.
/// The app's local socket uses the same framing, so the host can pass messages straight through.
enum MessageFrame {
    /// Requests and replies here are a few KB; Chrome's own cap toward the host is 4 GB, ours is tiny.
    static let maximumLength = 64 * 1024

    static func encode(_ message: Data) throws -> Data {
        guard message.count <= maximumLength else { throw MessageFrameError.tooLarge }
        var length = UInt32(message.count).littleEndian
        return Data(bytes: &length, count: 4) + message
    }

    /// Reads one frame. Nil at a clean end of input (Chrome closed the pipe).
    static func read(from source: (Int) throws -> Data) throws -> Data? {
        let header = try source(4)
        if header.isEmpty { return nil }
        guard header.count == 4 else { throw MessageFrameError.truncated }
        let length = header.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) }
        guard length <= maximumLength else { throw MessageFrameError.tooLarge }
        let message = try source(length)
        guard message.count == length else { throw MessageFrameError.truncated }
        return message
    }
}

extension FileHandle {
    /// Keeps reading until `count` bytes arrived or the input ended.
    func readExactly(_ count: Int) throws -> Data {
        var collected = Data()
        while collected.count < count {
            guard let chunk = try read(upToCount: count - collected.count), !chunk.isEmpty else { break }
            collected.append(chunk)
        }
        return collected
    }
}
