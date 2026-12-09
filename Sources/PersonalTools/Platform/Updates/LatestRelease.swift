import Foundation

/// The newest published release on GitHub, with the two files an update needs.
/// Nothing here is trusted yet: the DMG is checked against its signature before use.
struct LatestRelease: Equatable {
    let version: AppVersion
    let notesURL: URL
    let diskImageURL: URL
    let signatureURL: URL

    private static let endpoint = URL(string: "https://api.github.com/repos/ppabcd/personal-tools/releases/latest")

    private struct Response: Decodable {
        struct Asset: Decodable {
            let name: String
            let browserDownloadUrl: URL
        }

        let tagName: String
        let htmlUrl: URL
        let assets: [Asset]
    }

    static func fetch(using session: URLSession) async throws -> LatestRelease? {
        guard let endpoint else { return nil }
        var request = URLRequest(url: endpoint)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("PersonalTools-Updater", forHTTPHeaderField: "User-Agent")
        let (body, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.unavailable }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return release(from: try decoder.decode(Response.self, from: body))
    }

    /// Releases from before signed updates have no .sig file and are simply not offered.
    private static func release(from response: Response) -> LatestRelease? {
        guard let version = AppVersion(response.tagName) else { return nil }
        let diskImageName = "PersonalTools-\(version).dmg"
        let assets = Dictionary(response.assets.map { ($0.name, $0.browserDownloadUrl) }, uniquingKeysWith: { first, _ in first })
        guard let diskImage = assets[diskImageName], let signature = assets[diskImageName + ".sig"],
              diskImage.scheme == "https", signature.scheme == "https"
        else { return nil }
        return LatestRelease(version: version, notesURL: response.htmlUrl, diskImageURL: diskImage, signatureURL: signature)
    }
}

enum UpdateError: LocalizedError, Equatable {
    case unavailable
    case tooLarge
    case badSignature
    case unexpectedContents(String)
    case cannotReplace(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: "Couldn't reach GitHub to check for updates."
        case .tooLarge: "The update download was larger than expected."
        case .badSignature: "The update isn't signed by Personal Tools' release key, so it wasn't installed."
        case .unexpectedContents(let detail): "The update didn't look right (\(detail)), so it wasn't installed."
        case .cannotReplace(let reason): "Couldn't install the update: \(reason)"
        }
    }
}
