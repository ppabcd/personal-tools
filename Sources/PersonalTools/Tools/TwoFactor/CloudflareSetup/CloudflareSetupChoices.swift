import Foundation

enum CloudflareSetupError: LocalizedError {
    case missingToken
    case nothingChosen

    var errorDescription: String? {
        switch self {
        case .missingToken: "Paste a Cloudflare API token."
        case .nothingChosen: "Choose at least one thing to set up."
        }
    }
}

/// What the person picked on the setup screen. Backup and email codes can be set up together
/// with one token, or each on its own.
struct CloudflareSetupChoices {
    var apiToken = ""
    var includesBackup = false
    var bucket = R2BackupGuide.suggestedBucket
    var includesEmailCodes = false
    var emailCodes = EmailRelaySetupRequest()

    var scope: CloudflareSetupScope {
        CloudflareSetupScope(
            emailCodesDomain: includesEmailCodes ? emailCodes.domain : nil,
            includesBackup: includesBackup
        )
    }

    /// Everything is checked before the first API call, so a typo can't leave a half-done setup.
    func validated() throws -> ValidatedCloudflareSetup {
        let token = apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw CloudflareSetupError.missingToken }
        guard includesBackup || includesEmailCodes else { throw CloudflareSetupError.nothingChosen }
        return ValidatedCloudflareSetup(
            apiToken: token,
            backupBucket: includesBackup ? try R2Credentials.validatedBucket(bucket) : nil,
            emailCodes: includesEmailCodes ? try emailCodes.validated() : nil
        )
    }
}

struct ValidatedCloudflareSetup {
    let apiToken: String
    let backupBucket: String?
    let emailCodes: EmailRelaySetupRequest?
}
