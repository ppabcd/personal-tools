import Foundation

/// What the setup-only Cloudflare API token may set up. Each choice adds only the permissions it needs.
struct CloudflareSetupScope: Equatable {
    var emailCodesDomain: String?
    var includesBackup: Bool

    var includesEmailCodes: Bool { emailCodesDomain != nil }
}

/// How to make the API token setup needs: the least the provisioners call, short-lived.
enum CloudflareTokenGuide {
    struct Permission {
        let scope: String
        let name: String
        let level: String

        var line: String { "\(scope) → \(name) → \(level)" }
    }

    static let tokenName = "Personal Tools setup"
    static let tokensPageURL = URL(string: "https://dash.cloudflare.com/profile/api-tokens")

    static let emailCodesPermissions = [
        Permission(scope: "Account", name: "Workers Scripts", level: "Edit"),
        Permission(scope: "Zone", name: "Email Routing Rules", level: "Edit"),
        Permission(scope: "Zone", name: "Zone", level: "Read"),
        Permission(scope: "Zone", name: "Zone Settings", level: "Read"),
    ]

    /// Account API Tokens lets setup mint the backup's own key, limited to the one bucket.
    static let backupPermissions = [
        Permission(scope: "Account", name: "Workers R2 Storage", level: "Edit"),
        Permission(scope: "Account", name: "Account API Tokens", level: "Edit"),
    ]

    static func permissions(for scope: CloudflareSetupScope) -> [Permission] {
        (scope.includesEmailCodes ? emailCodesPermissions : []) + (scope.includesBackup ? backupPermissions : [])
    }

    static func guide(for scope: CloudflareSetupScope) -> SetupGuide {
        SetupGuide(
            title: "How to create the token",
            steps: manualSteps(for: scope),
            agentPrompt: agentPrompt(for: scope),
            pageTitle: "Open API Tokens",
            pageURL: tokensPageURL
        )
    }

    static func manualSteps(for scope: CloudflareSetupScope) -> [String] {
        [
            "Cloudflare dashboard → My Profile → API Tokens → Create Token → Custom token.",
            "Name it “\(tokenName)”.",
            "Permissions: " + permissions(for: scope).map(\.line).joined(separator: "; ") + ".",
            "Account Resources: Include → your account (only that one).",
            scope.emailCodesDomain.map { "Zone Resources: Include → Specific zone → \(zoneLabel($0))." },
            "TTL: end tomorrow. Create the token and paste it above.",
            "Once setup succeeds you can delete this token: the app never stores it.",
        ].compactMap { $0 }
    }

    /// For a browser AI agent. It stops before creating the token and never handles its value.
    static func agentPrompt(for scope: CloudflareSetupScope) -> String {
        let permissionLines = permissions(for: scope).enumerated()
            .map { "  \($0.offset + 1). \($0.element.line)" }
            .joined(separator: "\n")
        let zoneLine = scope.emailCodesDomain.map { "\n- Zone Resources: Include → Specific zone → \(zoneLabel($0))" } ?? ""
        return """
        Help me create a Cloudflare API token at dash.cloudflare.com (I'm already signed in).

        Go to My Profile → API Tokens → Create Token → Custom token (Get started) and fill in:
        - Token name: "\(tokenName)"
        - Permissions:
        \(permissionLines)
        - Account Resources: Include → my account (only that one)\(zoneLine)
        - TTL: ends tomorrow
        Don't add any other permission and don't choose "All zones" or "All accounts".

        Stop on the Summary page and show me the summary before pressing Create Token.
        After the token is created, do NOT read, copy or write the token value anywhere,
        including this chat. I'll copy it myself.
        """
    }

    private static func zoneLabel(_ domain: String) -> String {
        let trimmed = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return trimmed.isEmpty ? "[YOUR DOMAIN]" : trimmed
    }
}
