import Foundation

/// Reads Google Authenticator's "Transfer accounts" QR: `otpauth-migration://offline?data=<protobuf>`.
enum AuthenticatorMigrationParser {
    private enum PayloadField {
        static let otpParameters = 1
    }

    private enum EntryField {
        static let secret = 1
        static let name = 2
        static let issuer = 3
        static let algorithm = 4
        static let digitCount = 5
        static let otpType = 6
    }

    private static let unspecifiedType: UInt64 = 0
    private static let totpType: UInt64 = 2
    private static let eightDigitsValue: UInt64 = 2
    private static let algorithmsByValue: [UInt64: OTPAlgorithm] = [1: .sha1, 2: .sha256, 3: .sha512]

    static func accounts(from uri: String) throws -> [OTPAccount] {
        let payload = try decodedMessage(try payloadBytes(from: uri))
        let entries = try payload.repeatedBytes(field: PayloadField.otpParameters).map(decodedMessage)
        let accounts = entries.compactMap(account(from:))
        guard !accounts.isEmpty else { throw OTPImportError.noTOTPAccounts }
        return accounts
    }

    private static func payloadBytes(from uri: String) throws -> Data {
        let encoded = URLComponents(string: uri)?.queryItems?.first { $0.name == "data" }?.value
        guard let encoded, let bytes = Data(base64Encoded: standardBase64(encoded)) else {
            throw OTPImportError.malformed("the export link")
        }
        return bytes
    }

    /// Exports show up URL-safe and unpadded, or with "+" turned into spaces by whatever copied them.
    private static func standardBase64(_ encoded: String) -> String {
        let standard = encoded
            .replacingOccurrences(of: " ", with: "+")
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let paddingLength = (4 - standard.count % 4) % 4
        return standard + String(repeating: "=", count: paddingLength)
    }

    private static func decodedMessage(_ bytes: Data) throws -> ProtobufMessage {
        do {
            return try ProtobufMessage(decoding: bytes)
        } catch {
            throw OTPImportError.malformed("the export data")
        }
    }

    private static func account(from entry: ProtobufMessage) -> OTPAccount? {
        guard isTOTP(entry), let secret = entry.bytes(field: EntryField.secret), !secret.isEmpty else { return nil }
        let label = AccountLabel.parsing(
            label: entry.string(field: EntryField.name),
            explicitIssuer: entry.string(field: EntryField.issuer)
        )
        var account = OTPAccount(label: label, secret: secret)
        account.digits = entry.varint(field: EntryField.digitCount) == eightDigitsValue ? 8 : OTPAccount.defaultDigits
        account.algorithm = algorithmsByValue[entry.varint(field: EntryField.algorithm) ?? 0] ?? .sha1
        return account
    }

    private static func isTOTP(_ entry: ProtobufMessage) -> Bool {
        let type = entry.varint(field: EntryField.otpType) ?? unspecifiedType
        return type == totpType || type == unspecifiedType
    }
}
