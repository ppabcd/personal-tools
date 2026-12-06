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

    /// Checked again here so a tampered relay can't make the app open anything but Google.
    static func confirmationLink(from text: String?) -> URL? {
        guard let text, let url = URL(string: text), url.scheme == "https",
              let host = url.host(), confirmationHosts.contains(host)
        else { return nil }
        return url
    }

    init(delivery: RelayDelivery, contents: EmailCodeContents) {
        self.init(
            id: delivery.id,
            sender: contents.sender,
            subject: contents.subject,
            code: contents.code,
            confirmationLink: Self.confirmationLink(from: contents.link),
            receivedAt: Date(timeIntervalSince1970: delivery.receivedAt / Self.millisecondsPerSecond),
            expiresAt: Date(timeIntervalSince1970: delivery.expiresAt / Self.millisecondsPerSecond)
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
