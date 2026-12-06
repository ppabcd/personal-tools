import Foundation

struct CloudflareAPIError: LocalizedError {
    let statusCode: Int
    let messages: [String]

    var errorDescription: String? {
        let detail = messages.isEmpty ? "HTTP \(statusCode)" : messages.joined(separator: " ")
        return "Cloudflare: \(detail)"
    }
}

struct CloudflareRequest {
    var method = "GET"
    var path: String
    var body: Data?
    var contentType = "application/json"

    static func json(_ method: String, _ path: String, _ payload: some Encodable) throws -> CloudflareRequest {
        CloudflareRequest(method: method, path: path, body: try CloudflareAPI.encoder.encode(payload))
    }
}

/// For calls whose `result` doesn't matter (or is null).
struct IgnoredResult: Decodable {
    init() {}
    init(from decoder: Decoder) throws {}
}

/// The Cloudflare v4 REST API with a user-supplied API token. Used only during setup:
/// this type never stores the token (see KeptCloudflareToken for the opt-in day).
struct CloudflareAPI {
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return encoder
    }()

    private static let baseURL = "https://api.cloudflare.com/client/v4"

    private static let idPattern = #/[a-f0-9]{32}/#
    private static let subdomainPattern = #/[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?/#

    private let token: String
    private let session = URLSession(configuration: .ephemeral)

    init(token: String) {
        self.token = token
    }

    func result<Result: Decodable>(of request: CloudflareRequest, as type: Result.Type) async throws -> Result {
        let (body, response) = try await session.data(for: try urlRequest(for: request), delegate: RefusesRedirects())
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        let envelope = decodedEnvelope(Result.self, from: body)
        guard let envelope, envelope.success else {
            throw CloudflareAPIError(statusCode: statusCode, messages: envelope?.errors.map(\.message) ?? [])
        }
        if let result = envelope.result { return result }
        if let ignored = IgnoredResult() as? Result { return ignored }
        throw CloudflareAPIError(statusCode: statusCode, messages: ["The response had no result."])
    }

    /// Account, zone and other ids from responses go into later request paths, so only the
    /// 32-hex form Cloudflare uses is accepted.
    static func checkedID(_ id: String) throws -> String {
        guard id.wholeMatch(of: idPattern) != nil else {
            throw CloudflareAPIError(statusCode: 0, messages: ["Unexpected id in Cloudflare's answer."])
        }
        return id
    }

    /// A workers.dev subdomain becomes part of the URL that later receives the device token.
    static func checkedSubdomain(_ subdomain: String) throws -> String {
        guard subdomain.wholeMatch(of: subdomainPattern) != nil else {
            throw CloudflareAPIError(statusCode: 0, messages: ["Unexpected workers.dev subdomain."])
        }
        return subdomain
    }

    private func urlRequest(for request: CloudflareRequest) throws -> URLRequest {
        guard let url = URL(string: Self.baseURL + request.path) else {
            throw CloudflareAPIError(statusCode: 0, messages: ["Invalid API path."])
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        urlRequest.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        urlRequest.setValue(request.contentType, forHTTPHeaderField: "Content-Type")
        return urlRequest
    }

    /// Nil for non-JSON error pages; the caller then reports the HTTP status instead.
    private func decodedEnvelope<Result: Decodable>(_ type: Result.Type, from body: Data) -> ResponseEnvelope<Result>? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try? decoder.decode(ResponseEnvelope<Result>.self, from: body)
    }
}

private struct ResponseEnvelope<Result: Decodable>: Decodable {
    struct Message: Decodable {
        let message: String
    }

    let success: Bool
    let errors: [Message]
    let result: Result?
}

/// The token rides in the Authorization header, so a redirect anywhere is refused rather than followed.
private final class RefusesRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    // strict-rules: ignore KR005 URLSessionTaskDelegate fixes this signature
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }
}
