import Foundation

/// Backup codes of a website without an account in the 2FA tab, such as one that signs in
/// with codes by email or SMS.
struct SecretEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    var title = ""
    var account = ""
    var backupCodes: [BackupCode] = []

    var hasTitle: Bool { !title.trimmingCharacters(in: .whitespaces).isEmpty }

    func matches(searchQuery: String) -> Bool {
        let query = searchQuery.trimmingCharacters(in: .whitespaces)
        return query.isEmpty || "\(title) \(account)".localizedCaseInsensitiveContains(query)
    }
}

extension Array where Element == SecretEntry {
    /// What's here wins; a restored backup only adds entries and codes that are missing.
    func merging(_ backedUp: [SecretEntry]) -> [SecretEntry] {
        backedUp.reduce(into: self) { merged, other in
            if let index = merged.firstIndex(where: { $0.id == other.id }) {
                merged[index].backupCodes = merged[index].backupCodes.merging(other.backupCodes)
            } else {
                merged.append(other)
            }
        }
    }
}
