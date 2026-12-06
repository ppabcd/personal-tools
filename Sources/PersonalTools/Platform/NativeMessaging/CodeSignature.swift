import Darwin
import Foundation
import Security

/// Who is on the other end, judged by code signature rather than by name or path.
enum CodeSignature {
    /// Team IDs of the browsers allowed to launch the native messaging host.
    private static let browserTeams = [
        "EQHXZ8M8AV", // Google Chrome
        "KL8N8XSYF4", // Brave
        "UBF8T346G9", // Microsoft Edge
        "S6N382Y83G", // Arc
    ]
    private static let ancestorsChecked = 4

    /// True when the peer is this very app (the host mode of the same signed binary).
    static func isThisApp(auditToken: audit_token_t) -> Bool {
        var token = auditToken
        let tokenBytes = Data(bytes: &token, count: MemoryLayout<audit_token_t>.size)
        guard let peer = guestCode([kSecGuestAttributeAudit: tokenBytes]), let requirement = ownRequirement() else {
            return false
        }
        return SecCodeCheckValidity(peer, [], requirement) == errSecSuccess
    }

    /// True when one of the nearest ancestors of this process is a known, validly signed browser.
    static func wasLaunchedByBrowser() -> Bool {
        let requirements = browserTeams.compactMap { team in
            requirement("anchor apple generic and certificate leaf[subject.OU] = \"\(team)\"")
        }
        var pid = getppid()
        for _ in 0..<ancestorsChecked where pid > 1 {
            if let code = guestCode([kSecGuestAttributePid: pid]), satisfiesAny(code, requirements) { return true }
            pid = parentPID(of: pid)
        }
        return false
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

    private static func parentPID(of pid: pid_t) -> pid_t {
        var process = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        var query: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&query, 4, &process, &size, nil, 0) == 0, size > 0 else { return 0 }
        return process.kp_eproc.e_ppid
    }
}
