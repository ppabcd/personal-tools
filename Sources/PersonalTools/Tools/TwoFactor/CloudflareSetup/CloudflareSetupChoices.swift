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
    /// Keep the pasted token in the Keychain for a day (see KeptCloudflareToken).
    var keepsToken = false
    /// When a kept token is there, an empty field means "use it".
    var keptTokenExpiresAt: Date?
    var includesBackup = false
    var bucket = R2BackupGuide.suggestedBucket
    var includesEmailCodes = false
    var emailCodes = EmailRelaySetupRequest()
    /// The domain of the relay this Mac already has, if any. With one, email codes are only
    /// updated (new Worker code, same address, key and senders) unless the owner starts over.
    var configuredRelayDomain: String?
    var startsEmailCodesOver = false

    var updatesEmailCodes: Bool {
        includesEmailCodes && configuredRelayDomain != nil && !startsEmailCodesOver
    }

    var scope: CloudflareSetupScope {
        let domain = updatesEmailCodes ? configuredRelayDomain : emailCodes.domain
        return CloudflareSetupScope(emailCodesDomain: includesEmailCodes ? domain : nil, includesBackup: includesBackup)
    }

    /// Everything is checked before the first API call, so a typo can't leave a half-done setup.
    func validated() throws -> ValidatedCloudflareSetup {
        let token = apiToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { throw CloudflareSetupError.missingToken }
        guard includesBackup || includesEmailCodes else { throw CloudflareSetupError.nothingChosen }
        return ValidatedCloudflareSetup(
            apiToken: token,
            backupBucket: includesBackup ? try R2Credentials.validatedBucket(bucket) : nil,
            emailCodes: includesEmailCodes && !updatesEmailCodes ? try emailCodes.validated() : nil,
            updatesEmailCodes: updatesEmailCodes
        )
    }
}

struct ValidatedCloudflareSetup {
    let apiToken: String
    let backupBucket: String?
    let emailCodes: EmailRelaySetupRequest?
    let updatesEmailCodes: Bool

    func includes(_ step: CloudflareSetupStep) -> Bool {
        if step.isBackup { return backupBucket != nil }
        if updatesEmailCodes { return step == .findZone || step == .deployWorker }
        return emailCodes != nil
    }
}
