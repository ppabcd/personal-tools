import Foundation

enum EncodingTransforms {
    /// Decodes when the input is Base64 (standard or URL-safe), and always shows the encodings too.
    static func base64(_ input: String) throws -> [DevOutput] {
        let encoded = Data(input.utf8).base64EncodedString()
        var outputs: [DevOutput] = []
        if let decoded = try? base64URLBytes(input) {
            outputs.append(DevOutput(label: "Decoded", value: readable(decoded), isMultiline: true))
        }
        outputs.append(DevOutput(label: "Encoded", value: encoded))
        outputs.append(DevOutput(label: "Encoded (URL-safe)", value: urlSafe(encoded)))
        return outputs
    }

    static func url(_ input: String) -> [DevOutput] {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?/#")
        var outputs = [
            DevOutput(label: "Decoded", value: input.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? input),
            DevOutput(label: "Encoded", value: input.addingPercentEncoding(withAllowedCharacters: allowed) ?? input),
        ]
        let queryItems = URLComponents(string: input)?.queryItems ?? []
        if !queryItems.isEmpty {
            let lines = queryItems.map { "\($0.name) = \($0.value ?? "")" }.joined(separator: "\n")
            outputs.append(DevOutput(label: "Query parameters", value: lines, isMultiline: true))
        }
        return outputs
    }

    /// Accepts both alphabets and missing padding, as JWTs and URLs drop it.
    static func base64URLBytes(_ text: String) throws -> Data {
        var standard = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        standard += String(repeating: "=", count: (4 - standard.count % 4) % 4)
        guard let decoded = Data(base64Encoded: standard) else {
            throw DevToolError(message: "Not valid Base64.")
        }
        return decoded
    }

    /// UTF-8 text when it is text, otherwise hex, so binary doesn't turn into garbage.
    static func readable(_ bytes: Data) -> String {
        if let text = String(data: bytes, encoding: .utf8), !text.contains("\u{FFFD}") { return text }
        return bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
    }

    private static func urlSafe(_ base64: String) -> String {
        base64.replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
