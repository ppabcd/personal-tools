import Foundation

/// One labelled result, e.g. "Payload" or "SHA-256".
struct DevOutput: Identifiable, Equatable {
    let label: String
    let value: String
    var isMultiline = false

    var id: String { label }
}

struct DevToolError: LocalizedError, Equatable {
    let message: String

    var errorDescription: String? { message }
}

enum DevTool: String, CaseIterable, Identifiable {
    case auto, jwt, json, base64, url, timestamp, hash, uuid, ulid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: "Auto-detect"
        case .jwt: "JWT Decode"
        case .json: "JSON Format"
        case .base64: "Base64"
        case .url: "URL Encode/Decode"
        case .timestamp: "Timestamp"
        case .hash: "Hash"
        case .uuid: "UUID"
        case .ulid: "ULID"
        }
    }

    var placeholder: String {
        switch self {
        case .auto: "Paste a JWT, JSON, Base64, URL, timestamp…"
        case .timestamp: "Unix seconds or ms, or an ISO date. Empty = now."
        case .uuid: "How many? (default 1)"
        case .ulid: "How many? (default 1) Or paste a ULID to read its time."
        default: "Input"
        }
    }

    /// Results that may carry a pasted token's contents go through the self-clearing clipboard;
    /// generated or one-way values (UUIDs, hashes, times) use the normal one so they stay pasteable.
    func copiesConcealed(for input: String) -> Bool {
        switch self {
        case .auto: DevTool.detected(in: input).copiesConcealed(for: input)
        case .jwt, .json, .base64, .url: true
        case .timestamp, .hash, .uuid, .ulid: false
        }
    }

    /// Tools that make something from nothing still answer for an empty input.
    var acceptsEmptyInput: Bool { [.timestamp, .uuid, .ulid].contains(self) }

    func outputs(for input: String, now: Date = Date()) throws -> [DevOutput] {
        switch self {
        case .auto: try DevTool.detected(in: input).outputs(for: input, now: now)
        case .jwt: try JWTTransform.decode(input, now: now)
        case .json: try JSONTransform.formatted(input)
        case .base64: try EncodingTransforms.base64(input)
        case .url: EncodingTransforms.url(input)
        case .timestamp: try TimestampTransform.convert(input, now: now)
        case .hash: HashTransform.digests(of: input)
        case .uuid: try HashTransform.uuids(count: input)
        case .ulid: try ULIDTransform.outputs(for: input, now: now)
        }
    }

    /// Cheapest, most specific checks first; anything unrecognised gets hashed.
    static func detected(in input: String) -> DevTool {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return .timestamp }
        if text.wholeMatch(of: #/[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]*/#) != nil, text.hasPrefix("ey") { return .jwt }
        if text.hasPrefix("{") || text.hasPrefix("[") { return .json }
        if ULIDTransform.looksLikeULID(text) { return .ulid }
        if text.wholeMatch(of: #/\d{9,13}(\.\d+)?/#) != nil || text.wholeMatch(of: #/\d{4}-\d{2}-\d{2}.*/#) != nil {
            return .timestamp
        }
        if text.contains("%") || text.hasPrefix("http") { return .url }
        if text.count >= 8, text.wholeMatch(of: #/[A-Za-z0-9+/_-]+={0,2}/#) != nil { return .base64 }
        return .hash
    }
}
