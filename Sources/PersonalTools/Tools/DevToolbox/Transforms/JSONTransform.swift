import Foundation

/// Pretty-prints and minifies JSON while keeping the original key order, which
/// JSONSerialization would lose. Validity is still checked by JSONSerialization.
enum JSONTransform {
    private static let indentUnit = "  "

    static func formatted(_ input: String) throws -> [DevOutput] {
        let pretty = try pretty(Data(input.utf8))
        return [
            DevOutput(label: "Formatted", value: pretty, isMultiline: true),
            DevOutput(label: "Minified", value: minified(input)),
        ]
    }

    static func pretty(_ json: Data) throws -> String {
        do {
            _ = try JSONSerialization.jsonObject(with: json, options: .fragmentsAllowed)
        } catch {
            throw DevToolError(message: "Not valid JSON: \((error as NSError).userInfo[NSDebugDescriptionErrorKey] ?? "")")
        }
        return reindented(String(decoding: json, as: UTF8.self))
    }

    static func minified(_ input: String) -> String {
        var scanner = JSONScanner()
        return input.reduce(into: "") { output, character in
            if scanner.isInsideString(after: character) || !character.isWhitespace { output.append(character) }
        }
    }

    private static func reindented(_ json: String) -> String {
        var scanner = JSONScanner()
        var depth = 0
        var output = ""
        for character in minified(json) {
            if scanner.isInsideString(after: character) {
                output.append(character)
                continue
            }
            output += piece(for: character, depth: &depth)
        }
        return output
    }

    private static func piece(for character: Character, depth: inout Int) -> String {
        switch character {
        case "{", "[":
            depth += 1
            return "\(character)\n" + String(repeating: indentUnit, count: depth)
        case "}", "]":
            depth -= 1
            return "\n" + String(repeating: indentUnit, count: depth) + "\(character)"
        case ",": return ",\n" + String(repeating: indentUnit, count: depth)
        case ":": return ": "
        default: return String(character)
        }
    }
}

/// Tracks whether a character sits inside a JSON string (quotes and escapes included).
private struct JSONScanner {
    private var isInString = false
    private var isEscaped = false

    mutating func isInsideString(after character: Character) -> Bool {
        if isEscaped {
            isEscaped = false
            return true
        }
        if isInString, character == "\\" { isEscaped = true }
        let wasInString = isInString
        if character == "\"" { isInString.toggle() }
        return wasInString || isInString
    }
}
