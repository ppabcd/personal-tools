import Foundation

enum OTPImportError: LocalizedError, Equatable {
    case invalidSecret
    case missingName
    case noTOTPAccounts
    case unsupported(String)
    case malformed(String)

    var errorDescription: String? {
        switch self {
        case .invalidSecret: "That secret key isn't valid Base32."
        case .missingName: "Give the account an issuer or a name."
        case .noTOTPAccounts: "The export has no time-based (TOTP) accounts."
        case .unsupported(let feature): "Not supported: \(feature)."
        case .malformed(let part): "Couldn't read \(part)."
        }
    }
}

enum OTPInputKind {
    case migrationLink
    case otpauthLink
    case secretKey

    init(of input: String) {
        let lowercased = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lowercased.hasPrefix("otpauth-migration://") {
            self = .migrationLink
        } else if lowercased.hasPrefix("otpauth://") {
            self = .otpauthLink
        } else {
            self = .secretKey
        }
    }
}

/// Turns whatever the user pastes or scans into accounts.
enum OTPImport {
    /// Far above any real export link (a full Google Authenticator QR holds under 3 KB).
    private static let maximumInputLength = 64 * 1024

    static func accounts(from text: String, manualLabel: AccountLabel = .empty) throws -> [OTPAccount] {
        guard text.utf8.count <= maximumInputLength else { throw OTPImportError.malformed("such a long input") }
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch OTPInputKind(of: input) {
        case .migrationLink: return try AuthenticatorMigrationParser.accounts(from: input)
        case .otpauthLink: return [try OTPAuthURIParser.account(from: input)]
        case .secretKey: return [try account(fromSecretKey: input, label: manualLabel)]
        }
    }

    private static func account(fromSecretKey secretKey: String, label: AccountLabel) throws -> OTPAccount {
        guard let secret = Base32.decode(secretKey), !secret.isEmpty else { throw OTPImportError.invalidSecret }
        let trimmedLabel = label.trimmed
        guard !trimmedLabel.isBlank else { throw OTPImportError.missingName }
        return OTPAccount(label: trimmedLabel, secret: secret)
    }
}
