import CryptoKit
import Foundation

enum R2ProvisioningError: LocalizedError {
    case accountAmbiguous(Int)
    case permissionGroupMissing
    case keyNeverWorked

    var errorDescription: String? {
        switch self {
        case .accountAmbiguous(let count):
            count == 0
                ? "The token can't see any Cloudflare account. Include your account in its Account Resources."
                : "The token can see \(count) accounts. Limit its Account Resources to one account."
        case .permissionGroupMissing:
            "Cloudflare didn't offer the R2 bucket permission needed for the backup key."
        case .keyNeverWorked:
            "The new R2 key wasn't accepted in time. Press Set Up again in a minute."
        }
    }
}

/// With a setup-only Cloudflare API token: makes the backup bucket (if missing) and a separate,
/// long-lived key that can only read and write objects in that one bucket. The setup token itself
/// is never stored; only the bucket key goes to the Keychain, like a manually made one.
struct R2BackupProvisioner {
    private struct Account: Decodable { let id: String }
    private struct PermissionGroup: Decodable { let id: String; let name: String }
    private struct CreatedToken: Decodable { let id: String; let value: String }

    private struct TokenPolicy: Encodable {
        struct GroupReference: Encodable { let id: String }

        let effect = "allow"
        let permissionGroups: [GroupReference]
        let resources: [String: String]
    }

    private struct NewToken: Encodable {
        let name: String
        let policies: [TokenPolicy]
    }

    private static let objectWritePermission = "Workers R2 Storage Bucket Item Write"
    private static let readinessAttempts = 8
    private static let readinessDelay = Duration.seconds(2)

    private let api: CloudflareAPI

    init(apiToken: String) {
        api = CloudflareAPI(token: apiToken)
    }

    func provision(bucket: String, onStep: @MainActor (CloudflareSetupStep) -> Void) async throws -> R2Credentials {
        await onStep(.prepareBucket)
        let accountID = try await onlyAccountID()
        try await ensureBucket(bucket, in: accountID)
        await onStep(.createBackupKey)
        let token = try await createBucketToken(for: bucket, in: accountID)
        let credentials = try R2Credentials(
            accountID: accountID,
            bucket: bucket,
            accessKeyID: token.id,
            secretAccessKey: SHA256.hash(data: Data(token.value.utf8)).map { String(format: "%02x", $0) }.joined()
        ).validated()
        try await waitUntilUsable(credentials)
        return credentials
    }

    private func onlyAccountID() async throws -> String {
        let accounts = try await api.result(of: CloudflareRequest(path: "/accounts"), as: [Account].self)
        guard accounts.count == 1, let account = accounts.first else {
            throw R2ProvisioningError.accountAmbiguous(accounts.count)
        }
        return try CloudflareAPI.checkedID(account.id)
    }

    private func ensureBucket(_ bucket: String, in accountID: String) async throws {
        let bucketsPath = "/accounts/\(accountID)/r2/buckets"
        do {
            _ = try await api.result(of: CloudflareRequest(path: "\(bucketsPath)/\(bucket)"), as: IgnoredResult.self)
        } catch let error as CloudflareAPIError where error.statusCode == 404 {
            // Standard storage class is the default: no minimum storage period, no retrieval fees.
            _ = try await api.result(of: try .json("POST", bucketsPath, ["name": bucket]), as: IgnoredResult.self)
        }
    }

    /// An R2 key is a Cloudflare API token: Access Key ID = token id, secret = SHA-256 of its value.
    private func createBucketToken(for bucket: String, in accountID: String) async throws -> CreatedToken {
        let groupsPath = "/accounts/\(accountID)/tokens/permission_groups"
        let groups = try await api.result(of: CloudflareRequest(path: groupsPath), as: [PermissionGroup].self)
        guard let objectWrite = groups.first(where: { $0.name == Self.objectWritePermission }) else {
            throw R2ProvisioningError.permissionGroupMissing
        }
        let policy = TokenPolicy(
            permissionGroups: [.init(id: objectWrite.id)],
            resources: ["com.cloudflare.edge.r2.bucket.\(accountID)_default_\(bucket)": "*"]
        )
        let newToken = NewToken(name: "Personal Tools – 2FA backup (\(bucket))", policies: [policy])
        return try await api.result(of: try .json("POST", "/accounts/\(accountID)/tokens", newToken), as: CreatedToken.self)
    }

    /// A brand-new key takes a few seconds to reach R2; until then requests are refused.
    private func waitUntilUsable(_ credentials: R2Credentials) async throws {
        let client = R2Client(credentials: credentials)
        for _ in 0..<Self.readinessAttempts {
            if (try? await client.objectKeys(withPrefix: BackupService.objectPrefix)) != nil { return }
            try await Task.sleep(for: Self.readinessDelay)
        }
        throw R2ProvisioningError.keyNeverWorked
    }
}
