import Foundation

/// The sender name to show, and text made safe to show in a notification.
enum MailSender {
    /// Header values are cut to this before any pattern runs on them.
    private static let maximumHeaderLength = 998
    private static let maximumSubjectLength = 200
    private static let namedSender = TextPattern(#"^\s*"?([^"<]+?)"?\s*<"#)
    private static let bracketedAddress = TextPattern("<([^<>]+)>")
    /// Control and bidirectional-override characters could disguise a subject or sender.
    private static let disguisingCharacters = TextPattern(#"[\u0000-\u001f\u007f-\u009f‎‏‪-‮⁦-⁩]"#)

    static func displayName(from header: String) -> String {
        let limited = String(header.prefix(maximumHeaderLength))
        if let name = namedSender.firstGroups(in: limited)?[1] {
            return displayable(name)
        }
        let address = bracketedAddress.firstGroups(in: limited)?[1] ?? limited
        return displayable(address)
    }

    static func displaySubject(_ subject: String) -> String {
        String(displayable(subject).prefix(maximumSubjectLength))
    }

    private static func displayable(_ text: String) -> String {
        disguisingCharacters.replacing(in: text, with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
