#if DEBUG
import Foundation

/// Made-up accounts, codes and a token for the README screenshots. Nothing here is real:
/// the secrets are fixed filler bytes and every address is on example.com.
@MainActor
enum ScreenshotSamples {
    static let relayAddress = "otp@example.com"

    static let accounts: [OTPAccount] = [
        account("GitHub", "alex@example.com", seed: 1),
        account("Google", "alex@example.com", seed: 2),
        account("Cloudflare", "alex@example.com", seed: 3),
        account("AWS", "alex-production", seed: 4),
        account("Slack", "Acme Inc", seed: 5),
        account("Figma", "alex@example.com", seed: 6),
        account("Vercel", "alex", seed: 7),
    ]

    static func emailCodes(now: Date) -> [EmailCode] {
        let samples: [(sender: String, subject: String, code: String, ageInSeconds: Double)] = [
            ("GitHub", "[GitHub] Please verify your device", "482913", 25),
            ("Acme Bank", "Your one-time password", "731044", 140),
            ("Cloudflare", "Your verification code", "259637", 320),
        ]
        return samples.map { sample in
            let receivedAt = now.addingTimeInterval(-sample.ageInSeconds)
            return EmailCode(
                id: UUID().uuidString, sender: sample.sender, subject: sample.subject, code: sample.code,
                confirmationLink: nil, receivedAt: receivedAt, expiresAt: receivedAt.addingTimeInterval(600)
            )
        }
    }

    /// A decodable JWT with an invented subject; the signature is filler, as the toolbox doesn't verify it.
    static func jwt(now: Date) -> String {
        let issuedAt = Int(now.timeIntervalSince1970) - 3600
        let header = #"{"alg":"HS256","typ":"JWT"}"#
        let payload = #"{"sub":"user_8f3a2c","name":"Alex Example","email":"alex@example.com","#
            + #""role":"admin","iat":\#(issuedAt),"exp":\#(issuedAt + 7200)}"#
        return [header, payload].map(base64URL).joined(separator: ".") + ".c2FtcGxlLXNpZ25hdHVyZQ"
    }

    private static func account(_ issuer: String, _ name: String, seed: UInt8) -> OTPAccount {
        let secret = Data((0..<20).map { UInt8(truncatingIfNeeded: Int($0) * 31 + Int(seed) * 17) })
        return OTPAccount(label: AccountLabel(issuer: issuer, name: name), secret: secret)
    }

    private static func base64URL(_ text: String) -> String {
        Data(text.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Accounts held in memory only, so rendering screenshots never reads or writes the Keychain.
final class SampleAccountVault: AccountVault {
    private var accounts: [OTPAccount]

    init(accounts: [OTPAccount]) {
        self.accounts = accounts
    }

    func loadAccounts() throws -> [OTPAccount] { accounts }
    func saveAccounts(_ accounts: [OTPAccount]) throws { self.accounts = accounts }
}

/// No secrets, and nothing kept, while rendering screenshots.
struct SampleSecretVault: SecretVault {
    func loadEntries() throws -> [SecretEntry] { [] }
    func saveEntries(_ entries: [SecretEntry]) throws {}
}

/// Reports a configured backup so the screenshot shows the "backed up" state; never stores anything.
struct SampleBackupSecrets: BackupSecrets {
    func loadKey() throws -> BackupKey? { nil }
    func saveKey(_ key: BackupKey) throws {}
    func loadCredentials() throws -> R2Credentials? {
        R2Credentials(accountID: String(repeating: "0", count: 32), bucket: "personal-tools-backup")
    }
    func saveCredentials(_ credentials: R2Credentials) throws {}
    func deleteCredentials() throws {}
}

/// Backups never leave the Mac while rendering screenshots: every call fails.
struct OfflineBackupStorage: BackupStorage {
    struct OfflineError: Error {}

    func upload(_ blob: Data, as objectKey: String) async throws { throw OfflineError() }
    func download(_ objectKey: String) async throws -> Data { throw OfflineError() }
    func objectKeys(withPrefix prefix: String) async throws -> [String] { throw OfflineError() }
    func delete(_ objectKey: String) async throws { throw OfflineError() }
}

extension BackupRoute {
    static let offlineSamples = BackupRoute(readContents: { BackupContents() }, makeStorage: { _ in OfflineBackupStorage() })
}
#endif
