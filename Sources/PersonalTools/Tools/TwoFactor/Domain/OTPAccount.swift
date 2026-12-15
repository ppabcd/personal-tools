import Foundation

enum OTPAlgorithm: String, Codable {
    case sha1, sha256, sha512
}

struct AccountLabel: Equatable {
    var issuer: String
    var name: String

    static let empty = AccountLabel(issuer: "", name: "")

    var isBlank: Bool { issuer.isEmpty && name.isEmpty }

    var trimmed: AccountLabel {
        AccountLabel(
            issuer: issuer.trimmingCharacters(in: .whitespaces),
            name: name.trimmingCharacters(in: .whitespaces)
        )
    }

    /// Labels arrive as "Issuer:name" or just "name"; an explicit issuer wins over the prefix.
    static func parsing(label: String, explicitIssuer: String?) -> AccountLabel {
        let parts = label.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        let prefixIssuer = parts.count == 2 ? parts[0] : ""
        let issuer = explicitIssuer.flatMap { $0.isEmpty ? nil : $0 } ?? prefixIssuer
        return AccountLabel(issuer: issuer, name: parts.last ?? "")
    }
}

struct OTPAccount: Codable, Identifiable, Hashable {
    static let defaultDigits = 6
    static let defaultPeriod = 30
    static let supportedDigits = 6...8
    /// Up to five minutes: longer periods exist only in malformed links, and a code would barely rotate.
    static let supportedPeriods = 1...300

    var id = UUID()
    var issuer: String
    var name: String
    var secret: Data
    var digits = OTPAccount.defaultDigits
    var period = OTPAccount.defaultPeriod
    var algorithm = OTPAlgorithm.sha1
    /// Sites (registrable domains, e.g. "dicoding.com") the browser extension remembered for this account.
    var websites: [String] = []
    /// Single-use codes from the website itself, for when this account's 2FA code isn't available.
    var backupCodes: [BackupCode] = []

    init(label: AccountLabel, secret: Data) {
        self.issuer = label.issuer
        self.name = label.name
        self.secret = secret
    }

    var label: AccountLabel {
        get { AccountLabel(issuer: issuer, name: name) }
        set { (issuer, name) = (newValue.issuer, newValue.name) }
    }

    var title: String { issuer.isEmpty ? name : issuer }
    var subtitle: String { issuer.isEmpty ? "" : name }

    func code(at date: Date) -> String {
        TOTPGenerator.code(for: self, at: date)
    }

    func secondsRemaining(at date: Date) -> Int {
        period - Int(date.timeIntervalSince1970) % period
    }

    func matches(searchQuery: String) -> Bool {
        let query = searchQuery.trimmingCharacters(in: .whitespaces)
        return query.isEmpty || "\(issuer) \(name)".localizedCaseInsensitiveContains(query)
    }
}

extension OTPAccount {
    private enum CodingKeys: String, CodingKey {
        case id, issuer, name, secret, digits, period, algorithm, websites, backupCodes
    }

    /// Written by hand only so accounts saved before `websites` and `backupCodes` existed still load.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        issuer = try container.decode(String.self, forKey: .issuer)
        name = try container.decode(String.self, forKey: .name)
        secret = try container.decode(Data.self, forKey: .secret)
        digits = try container.decode(Int.self, forKey: .digits)
        period = try container.decode(Int.self, forKey: .period)
        // Codes are computed with 10^digits and divided by the period: values no import could
        // produce (from a damaged backup, say) are refused here instead of trapping later.
        guard Self.supportedDigits.contains(digits), period > 0 else {
            throw DecodingError.dataCorruptedError(forKey: .period, in: container, debugDescription: "digits or period out of range")
        }
        algorithm = try container.decode(OTPAlgorithm.self, forKey: .algorithm)
        websites = try container.decodeIfPresent([String].self, forKey: .websites) ?? []
        backupCodes = try container.decodeIfPresent([BackupCode].self, forKey: .backupCodes) ?? []
    }
}
