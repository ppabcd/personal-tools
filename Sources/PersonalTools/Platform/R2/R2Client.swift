import Foundation

protocol BackupStorage {
    func upload(_ blob: Data, as objectKey: String) async throws
    func download(_ objectKey: String) async throws -> Data
    func objectKeys(withPrefix prefix: String) async throws -> [String]
    func delete(_ objectKey: String) async throws
}

struct R2HTTPError: LocalizedError {
    let statusCode: Int

    var errorDescription: String? {
        switch statusCode {
        case 401, 403: "R2 refused the credentials. Check the API token and that it can read and write this bucket."
        case 404: "R2 couldn't find that bucket or backup."
        default: "R2 returned HTTP \(statusCode)."
        }
    }
}

/// Cloudflare R2 through its S3-compatible API, over HTTPS only.
struct R2Client: BackupStorage {
    private struct Operation {
        var method: String
        var objectKey: String?
        var query: [String: String] = [:]
        var body = Data()
    }

    private static let listedKeyPattern = #/<Key>([^<]*)</Key>/#

    private let credentials: R2Credentials
    private let signer: S3RequestSigner
    private let session: URLSession

    /// Ephemeral session: no cookies, no cache, nothing about requests written to disk.
    init(credentials: R2Credentials, session: URLSession = URLSession(configuration: .ephemeral)) {
        self.credentials = credentials
        self.signer = S3RequestSigner(
            accessKeyID: credentials.accessKeyID,
            secretAccessKey: credentials.secretAccessKey,
            region: "auto"
        )
        self.session = session
    }

    func upload(_ blob: Data, as objectKey: String) async throws {
        _ = try await send(Operation(method: "PUT", objectKey: objectKey, body: blob))
    }

    func download(_ objectKey: String) async throws -> Data {
        try await send(Operation(method: "GET", objectKey: objectKey))
    }

    /// One page (up to 1,000 keys) is plenty: old backups are pruned to a handful.
    func objectKeys(withPrefix prefix: String) async throws -> [String] {
        let listing = try await send(Operation(method: "GET", query: ["list-type": "2", "prefix": prefix]))
        return String(decoding: listing, as: UTF8.self).matches(of: Self.listedKeyPattern).map { String($0.1) }
    }

    func delete(_ objectKey: String) async throws {
        _ = try await send(Operation(method: "DELETE", objectKey: objectKey))
    }

    private func send(_ operation: Operation) async throws -> Data {
        let (body, response) = try await session.data(for: signedURLRequest(for: operation))
        guard let statusCode = (response as? HTTPURLResponse)?.statusCode else { throw R2HTTPError(statusCode: 0) }
        guard (200..<300).contains(statusCode) else { throw R2HTTPError(statusCode: statusCode) }
        return body
    }

    private func signedURLRequest(for operation: Operation) -> URLRequest {
        let path = encodedPath(objectKey: operation.objectKey)
        let signable = SignableRequest(
            method: operation.method,
            host: credentials.endpointHost,
            path: path,
            query: operation.query,
            payloadHash: S3RequestSigner.hexSHA256(operation.body)
        )
        var request = URLRequest(url: url(path: path, query: operation.query))
        request.httpMethod = operation.method
        request.httpBody = operation.body.isEmpty ? nil : operation.body
        for (name, value) in signer.signedHeaders(for: signable, at: Date()) {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return request
    }

    private func encodedPath(objectKey: String?) -> String {
        let keySegments = objectKey?.split(separator: "/").map(String.init) ?? []
        return "/" + ([credentials.bucket] + keySegments).map(S3RequestSigner.uriEncode).joined(separator: "/")
    }

    private func url(path: String, query: [String: String]) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = credentials.endpointHost
        components.percentEncodedPath = path
        components.percentEncodedQuery = query.isEmpty ? nil : S3RequestSigner.canonicalQuery(query)
        guard let url = components.url else { preconditionFailure("validated credentials always form a URL") }
        return url
    }
}
