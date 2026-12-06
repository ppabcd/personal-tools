import CryptoKit
import Foundation

/// RFC 6238 time-based codes, using RFC 4226's dynamic truncation.
enum TOTPGenerator {
    private static let offsetMask: UInt8 = 0x0F
    private static let signBitMask: UInt8 = 0x7F

    static func code(for account: OTPAccount, at date: Date) -> String {
        let counter = timeStep(at: date, period: account.period)
        let mac = authenticationCode(for: counter, secret: account.secret, algorithm: account.algorithm)
        let number = truncatedNumber(from: mac) % powerOfTen(account.digits)
        return zeroPadded(number, toLength: account.digits)
    }

    private static func timeStep(at date: Date, period: Int) -> UInt64 {
        UInt64(floor(date.timeIntervalSince1970 / Double(period)))
    }

    private static func authenticationCode(for counter: UInt64, secret: Data, algorithm: OTPAlgorithm) -> [UInt8] {
        let message = withUnsafeBytes(of: counter.bigEndian) { Data($0) }
        let key = SymmetricKey(data: secret)
        switch algorithm {
        case .sha1: return Array(HMAC<Insecure.SHA1>.authenticationCode(for: message, using: key))
        case .sha256: return Array(HMAC<SHA256>.authenticationCode(for: message, using: key))
        case .sha512: return Array(HMAC<SHA512>.authenticationCode(for: message, using: key))
        }
    }

    private static func truncatedNumber(from mac: [UInt8]) -> UInt32 {
        let offset = Int(mac[mac.count - 1] & offsetMask)
        return UInt32(mac[offset] & signBitMask) << 24
            | UInt32(mac[offset + 1]) << 16
            | UInt32(mac[offset + 2]) << 8
            | UInt32(mac[offset + 3])
    }

    private static func powerOfTen(_ exponent: Int) -> UInt32 {
        (0..<exponent).reduce(1) { product, _ in product * 10 }
    }

    private static func zeroPadded(_ number: UInt32, toLength length: Int) -> String {
        let digits = String(number)
        return String(repeating: "0", count: max(0, length - digits.count)) + digits
    }
}
