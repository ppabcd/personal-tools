import Darwin
import Foundation
import Security

/// Who is on the other end, judged by code signature rather than by name or path.
enum CodeSignature {
    /// Each supported browser by its vendor's team and its own bundle identifiers: other apps from
    /// the same vendor (an editor, an updater) are signed by the same team and must not pass.
    private static let browsers: [(team: String, identifiers: [String])] = [
        ("EQHXZ8M8AV", ["com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary"]),
        ("KL8N8XSYF4", ["com.brave.Browser", "com.brave.Browser.beta", "com.brave.Browser.nightly"]),
        ("UBF8T346G9", ["com.microsoft.edgemac", "com.microsoft.edgemac.Beta", "com.microsoft.edgemac.Dev", "com.microsoft.edgemac.Canary"]),
        ("S6N382Y83G", ["company.thebrowser.Browser"]),
    ]

    /// True when the peer is this very app (the host mode of the same signed binary).
    static func isThisApp(auditToken: audit_token_t) -> Bool {
        var token = auditToken
        let tokenBytes = Data(bytes: &token, count: MemoryLayout<audit_token_t>.size)
        guard let peer = guestCode([kSecGuestAttributeAudit: tokenBytes]), let requirement = ownRequirement() else {
            return false
        }
        return SecCodeCheckValidity(peer, [], requirement) == errSecSuccess
    }

    /// True when the process that started this one is a known, validly signed browser. Chromium
    /// browsers start native hosts themselves, so only the direct parent is accepted.
    static func wasLaunchedByBrowser() -> Bool {
        let requirements = browsers.compactMap { browser in
            let identifiers = browser.identifiers.map { "identifier \"\($0)\"" }.joined(separator: " or ")
            return requirement("anchor apple generic and certificate leaf[subject.OU] = \"\(browser.team)\" and (\(identifiers))")
        }
        let parent = getppid()
        guard parent > 1, let code = guestCode([kSecGuestAttributePid: parent]) else { return false }
        return satisfiesAny(code, requirements)
    }

    private static func satisfiesAny(_ code: SecCode, _ requirements: [SecRequirement]) -> Bool {
        requirements.contains { SecCodeCheckValidity(code, [], $0) == errSecSuccess }
    }

    private static func guestCode(_ attributes: [CFString: Any]) -> SecCode? {
        var code: SecCode?
        let status = SecCodeCopyGuestWithAttributes(nil, attributes as CFDictionary, [], &code)
        return status == errSecSuccess ? code : nil
    }

    private static func ownRequirement() -> SecRequirement? {
        var selfCode: SecCode?
        var requirement: SecRequirement?
        guard SecCodeCopySelf([], &selfCode) == errSecSuccess, let selfCode,
              SecCodeCopyDesignatedRequirement(staticCode(of: selfCode), [], &requirement) == errSecSuccess
        else { return nil }
        return requirement
    }

    private static func staticCode(of code: SecCode) -> SecStaticCode {
        var staticCode: SecStaticCode?
        SecCodeCopyStaticCode(code, [], &staticCode)
        // A running SecCode always has a static counterpart; the force is a broken-system assertion.
        return staticCode!
    }

    private static func requirement(_ text: String) -> SecRequirement? {
        var requirement: SecRequirement?
        return SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess ? requirement : nil
    }
}
