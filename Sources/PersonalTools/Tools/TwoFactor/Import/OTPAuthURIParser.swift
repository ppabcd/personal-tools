import Foundation

/// Reads `otpauth://totp/Issuer:name?secret=…` links (Google's Key URI format).
enum OTPAuthURIParser {

    static func account(from uri: String) throws -> OTPAccount {
        let components = try totpComponents(of: uri)
        let parameters = queryParameters(of: components)
        let secret = try decodedSecret(parameters["secret"])
        let label = AccountLabel.parsing(label: labelText(of: components), explicitIssuer: parameters["issuer"])
        var account = OTPAccount(label: label, secret: secret)
        try applyOptionalSettings(parameters, to: &account)
        return account
    }

    private static func totpComponents(of uri: String) throws -> URLComponents {
        guard let components = URLComponents(string: uri) else { throw OTPImportError.malformed("the link") }
        let codeType = components.host?.lowercased() ?? "unknown"
        guard codeType == "totp" else {
            throw OTPImportError.unsupported("\(codeType.uppercased()) codes, only TOTP")
        }
        return components
    }

    private static func queryParameters(of components: URLComponents) -> [String: String] {
        let pairs = (components.queryItems ?? []).map { ($0.name.lowercased(), $0.value ?? "") }
        return Dictionary(pairs, uniquingKeysWith: { first, _ in first })
    }

    private static func decodedSecret(_ encodedSecret: String?) throws -> Data {
        guard let encodedSecret, let secret = Base32.decode(encodedSecret), !secret.isEmpty else {
            throw OTPImportError.invalidSecret
        }
        return secret
    }

    private static func labelText(of components: URLComponents) -> String {
        let path = components.path
        return path.hasPrefix("/") ? String(path.dropFirst()) : path
    }

    private static func applyOptionalSettings(_ parameters: [String: String], to account: inout OTPAccount) throws {
        if let digits = parameters["digits"].flatMap(Int.init), OTPAccount.supportedDigits.contains(digits) {
            account.digits = digits
        }
        if let periodText = parameters["period"] {
            guard let period = Int(periodText), OTPAccount.supportedPeriods.contains(period) else {
                throw OTPImportError.unsupported("a code period of \(periodText.prefix(12)) seconds")
            }
            account.period = period
        }
        guard let algorithmName = parameters["algorithm"]?.lowercased() else { return }
        guard let algorithm = OTPAlgorithm(rawValue: algorithmName) else {
            throw OTPImportError.unsupported("algorithm \(algorithmName)")
        }
        account.algorithm = algorithm
    }
}
