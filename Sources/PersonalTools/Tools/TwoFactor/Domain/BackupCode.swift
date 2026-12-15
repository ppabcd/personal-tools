import Foundation

/// A single-use code a website hands out for signing in when its 2FA code isn't available.
struct BackupCode: Codable, Hashable {
    let text: String
    var isUsed = false

    /// Sites show codes one per line or in columns, often numbered ("1. 1234 5678"). A single space
    /// stays, because some codes contain one.
    static func parsing(pastedText: String) -> [BackupCode] {
        pastedText
            .replacingOccurrences(of: #"[\r\n\t,;]+|\s{2,}"#, with: "\n", options: .regularExpression)
            .split(separator: "\n")
            .map { withoutListMarker($0.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.isEmpty }
            .map { BackupCode(text: $0) }
    }

    private static func withoutListMarker(_ line: String) -> String {
        line.replacingOccurrences(of: #"^(\d{1,2}[.)]|[-•*])(\s+|$)"#, with: "", options: .regularExpression)
    }
}

extension Array where Element == BackupCode {
    var unusedCount: Int { filter { !$0.isUsed }.count }

    /// Keeps the order of this list and adds what it lacks. A code used in either list stays used,
    /// since the website won't accept it again.
    func merging(_ others: [BackupCode]) -> [BackupCode] {
        others.reduce(into: self) { merged, other in
            if let index = merged.firstIndex(where: { $0.text == other.text }) {
                merged[index].isUsed = merged[index].isUsed || other.isUsed
            } else {
                merged.append(other)
            }
        }
    }
}
