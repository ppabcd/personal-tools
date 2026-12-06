import Foundation
import Security

/// ULID: 48-bit millisecond timestamp + 80 random bits, written as 26 Crockford Base32 characters,
/// so they sort by creation time. https://github.com/ulid/spec
enum ULIDTransform {
    static let length = 26
    private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")
    private static let timeCharacters = 10
    private static let randomByteCount = 10
    private static let maximumCount = 100

    static func looksLikeULID(_ text: String) -> Bool {
        text.count == length && text.uppercased().wholeMatch(of: #/[0-7][0-9A-HJKMNP-TV-Z]{25}/#) != nil
    }

    /// A pasted ULID is decoded; otherwise the input is how many to generate.
    static func outputs(for input: String, now: Date) throws -> [DevOutput] {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if looksLikeULID(text) { return try decoded(text, now: now) }
        guard let count = text.isEmpty ? 1 : Int(text), (1...maximumCount).contains(count) else {
            throw DevToolError(message: "Paste a ULID to read its time, or enter how many to make (1 to \(maximumCount)).")
        }
        let ulids = (0..<count).map { _ in encoded(milliseconds: milliseconds(of: now), randomness: randomBytes()) }
        return [
            DevOutput(label: count == 1 ? "ULID" : "\(count) ULIDs", value: ulids.joined(separator: "\n"), isMultiline: count > 1),
            DevOutput(label: "Lowercase", value: ulids.joined(separator: "\n").lowercased(), isMultiline: count > 1),
        ]
    }

    static func encoded(milliseconds: UInt64, randomness: [UInt8]) -> String {
        var timeBytes = (0..<6).map { UInt8(truncatingIfNeeded: milliseconds >> (8 * (5 - $0))) }
        timeBytes += randomness
        return base32(timeBytes)
    }

    static func timestamp(of ulid: String) throws -> UInt64 {
        let symbols = Array(ulid.uppercased().prefix(timeCharacters))
        return try symbols.reduce(UInt64(0)) { total, symbol in
            guard let value = alphabet.firstIndex(of: symbol) else { throw DevToolError(message: "Not a ULID.") }
            return total << 5 | UInt64(value)
        }
    }

    private static func decoded(_ ulid: String, now: Date) throws -> [DevOutput] {
        let milliseconds = try timestamp(of: ulid)
        let date = Date(timeIntervalSince1970: Double(milliseconds) / 1000)
        return [
            DevOutput(label: "Created", value: TimestampTransform.describe(date, relativeTo: now)),
            DevOutput(label: "Unix milliseconds", value: String(milliseconds)),
            DevOutput(label: "Randomness", value: String(ulid.uppercased().dropFirst(timeCharacters))),
        ]
    }

    /// 16 bytes = 128 bits, padded to 130 with two leading zero bits, then 5 bits per character.
    private static func base32(_ bytes: [UInt8]) -> String {
        let valueBits: [Bool] = bytes.flatMap { byte in (0..<8).map { (shift: Int) -> Bool in byte & (0x80 >> shift) != 0 } }
        var bits: [Bool] = [false, false] + valueBits
        var characters: [Character] = []
        while !bits.isEmpty {
            var index = 0
            for isSet in bits.prefix(5) { index = index << 1 | (isSet ? 1 : 0) }
            bits.removeFirst(min(5, bits.count))
            characters.append(alphabet[index])
        }
        return String(characters)
    }

    private static func milliseconds(of date: Date) -> UInt64 {
        UInt64(date.timeIntervalSince1970 * 1000)
    }

    private static func randomBytes() -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: randomByteCount)
        // The system CSPRNG doesn't fail in practice; if it ever did, all-zero randomness would be
        // caught by the status check, so fall back to Swift's (also cryptographically secure) generator.
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            return (0..<randomByteCount).map { _ in UInt8.random(in: .min ... .max) }
        }
        return bytes
    }
}
