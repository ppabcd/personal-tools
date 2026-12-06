import Foundation

enum R2CredentialsError: LocalizedError {
    case invalidAccountID
    case invalidBucket
    case missingAccessKey

    var errorDescription: String? {
        switch self {
        case .invalidAccountID: "The Account ID is the 32-character hex code from the R2 overview page."
        case .invalidBucket: "Bucket names use lowercase letters, numbers and dashes (3–63 characters)."
        case .missingAccessKey: "Fill in both the Access Key ID and the Secret Access Key."
        }
    }
}

struct R2Credentials: Codable, Equatable {
    private static let accountIDPattern = #/^[a-f0-9]{32}$/#
    private static let bucketPattern = #/^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$/#

    var accountID = ""
    var bucket = ""
    var accessKeyID = ""
    var secretAccessKey = ""

    /// The account ID becomes the request host, so it is held to the exact R2 format:
    /// nothing typed here can point requests at another server.
    var endpointHost: String { "\(accountID).r2.cloudflarestorage.com" }

    static func validatedBucket(_ name: String) throws -> String {
        let bucket = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard bucket.wholeMatch(of: bucketPattern) != nil else { throw R2CredentialsError.invalidBucket }
        return bucket
    }

    func validated() throws -> R2Credentials {
        let trimmed = trimmedCopy()
        guard trimmed.accountID.wholeMatch(of: Self.accountIDPattern) != nil else {
            throw R2CredentialsError.invalidAccountID
        }
        guard trimmed.bucket.wholeMatch(of: Self.bucketPattern) != nil else { throw R2CredentialsError.invalidBucket }
        guard !trimmed.accessKeyID.isEmpty, !trimmed.secretAccessKey.isEmpty else {
            throw R2CredentialsError.missingAccessKey
        }
        return trimmed
    }

    private func trimmedCopy() -> R2Credentials {
        R2Credentials(
            accountID: accountID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            bucket: bucket.trimmingCharacters(in: .whitespacesAndNewlines),
            accessKeyID: accessKeyID.trimmingCharacters(in: .whitespacesAndNewlines),
            secretAccessKey: secretAccessKey.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
}
