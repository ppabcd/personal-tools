import Foundation

/// A code pulled out of a forwarded email. `code` is nil when the email had no recognisable code.
struct EmailCode: Identifiable, Equatable {
    let id: String
    let sender: String
    let subject: String
    let code: String?
    /// Only for Gmail's forwarding confirmation, and only ever a Google mail-settings link.
    let confirmationLink: URL?
    let receivedAt: Date
    let expiresAt: Date

    var isActionable: Bool { code != nil || confirmationLink != nil }

    func isActive(at date: Date) -> Bool {
        expiresAt > date
    }

    /// "482 913" rather than "482913": easier to read and type back.
    var readableCode: String? {
        guard let code, code.count >= 6 else { return code }
        let middle = code.index(code.startIndex, offsetBy: code.count / 2)
        return "\(code[..<middle]) \(code[middle...])"
    }
}

extension EmailCode {
    private static let millisecondsPerSecond = 1000.0
    private static let confirmationHosts: Set = ["mail-settings.google.com", "mail.google.com"]
    /// The Worker's own limit; a code is never shown for longer, whatever the delivery says.
    private static let codeLifetimeMilliseconds = 10 * 60 * 1000.0

    /// Checked again here, as strictly as the Worker does, so a tampered relay can't make the app
    /// open anything but Google's mail settings.
    static func confirmationLink(from text: String?) -> URL? {
        guard let text, let url = URL(string: text), url.scheme == "https",
              let host = url.host(), confirmationHosts.contains(host), url.path().hasPrefix("/mail/")
        else { return nil }
        return url
    }

    /// The times come from inside the sealed contents when they are there: the outer delivery
    /// isn't encrypted, so a tampered transport could otherwise keep an old code listed for long.
    init(delivery: RelayDelivery, contents: EmailCodeContents) {
        let receivedAt = contents.receivedAt ?? delivery.receivedAt
        let expiresAt = min(delivery.expiresAt, receivedAt + Self.codeLifetimeMilliseconds)
        self.init(
            id: delivery.id,
            sender: contents.sender,
            subject: contents.subject,
            code: contents.code,
            confirmationLink: Self.confirmationLink(from: contents.link),
            receivedAt: Date(timeIntervalSince1970: receivedAt / Self.millisecondsPerSecond),
            expiresAt: Date(timeIntervalSince1970: expiresAt / Self.millisecondsPerSecond)
        )
    }
}

/// What the Worker pushes over the WebSocket: delivery metadata plus the sealed contents.
struct RelayDelivery: Decodable {
    let id: String
    let receivedAt: Double
    let expiresAt: Double
    let envelope: SealedEnvelope
}

struct SealedEnvelope: Decodable {
    let version: Int
    let ephemeralPublicKey: String
    let nonce: String
    let ciphertext: String

    private enum CodingKeys: String, CodingKey {
        case version = "v"
        case ephemeralPublicKey = "epk"
        case nonce
        case ciphertext = "ct"
    }
}

/// The sealed part, readable only on this Mac.
struct EmailCodeContents: Decodable, Equatable {
    let sender: String
    let subject: String
    let code: String?
    var link: String?
    /// Sealed by the Worker along with the code (milliseconds since 1970).
    var receivedAt: Double?
}

enum EmailRelayError: LocalizedError, Equatable {
    case malformedDelivery
    case unreadableDelivery
    case notConfigured

    var errorDescription: String? {
        switch self {
        case .malformedDelivery: "The relay sent something that isn't a code delivery."
        case .unreadableDelivery: "A code couldn't be decrypted with this Mac's key."
        case .notConfigured: "Email codes aren't set up on this Mac."
        }
    }
}
