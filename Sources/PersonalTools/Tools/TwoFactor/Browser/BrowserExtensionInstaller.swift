import Foundation

/// Puts the extension where the browser can load it, and registers this app as its native
/// messaging host, only for browsers that are installed and only for our extension's ID.
struct BrowserExtensionInstaller {
    static let hostName = "id.rezajuliandri.personaltools"
    /// Fixed by the public key in extension/manifest.json.
    static let extensionID = "kaoclfjglackfeljkkcabolmdhhehpgg"

    private struct HostManifest: Encodable {
        let name = BrowserExtensionInstaller.hostName
        let description = "Personal Tools 2FA codes"
        let path: String
        let type = "stdio"
        let allowedOrigins: [String]

        private enum CodingKeys: String, CodingKey {
            case name, description, path, type
            case allowedOrigins = "allowed_origins"
        }
    }

    /// Where each Chromium browser looks for native messaging hosts, relative to Application Support.
    private static let browserFolders = [
        "Google/Chrome",
        "Chromium",
        "BraveSoftware/Brave-Browser",
        "Microsoft Edge",
        "Arc/User Data",
    ]

    private let files = FileManager.default

    var extensionFolder: URL {
        URL.applicationSupportDirectory.appending(path: "\(Self.hostName)/BrowserExtension", directoryHint: .isDirectory)
    }

    func install() throws {
        try copyExtension()
        let manifest = try hostManifest()
        for folder in installedBrowserFolders() {
            let hosts = folder.appending(path: "NativeMessagingHosts", directoryHint: .isDirectory)
            try files.createDirectory(at: hosts, withIntermediateDirectories: true)
            try manifest.write(to: hosts.appending(path: "\(Self.hostName).json"), options: .atomic)
        }
    }

    /// Also removes the copied extension, so nothing of it is left behind once it's turned off.
    func uninstall() {
        for folder in installedBrowserFolders() {
            try? files.removeItem(at: folder.appending(path: "NativeMessagingHosts/\(Self.hostName).json"))
        }
        try? files.removeItem(at: extensionFolder)
    }

    /// A stable copy outside the app bundle, so reinstalling the app doesn't break the loaded extension.
    private func copyExtension() throws {
        guard let bundled = Bundle.main.resourceURL?.appending(path: "extension", directoryHint: .isDirectory),
              files.fileExists(atPath: bundled.path)
        else { throw CocoaError(.fileNoSuchFile) }
        try files.createDirectory(at: extensionFolder.deletingLastPathComponent(), withIntermediateDirectories: true)
        if files.fileExists(atPath: extensionFolder.path) { try files.removeItem(at: extensionFolder) }
        try files.copyItem(at: bundled, to: extensionFolder)
    }

    /// Browsers start whatever path the manifest names. A copy running from the disk image or from
    /// Gatekeeper's temporary translocation folder would leave a path that soon vanishes.
    private func hostManifest() throws -> Data {
        guard let executable = Bundle.main.executablePath else { throw CocoaError(.fileNoSuchFile) }
        guard !executable.hasPrefix("/Volumes/"), !executable.contains("/AppTranslocation/") else {
            throw BrowserExtensionInstallError.notInApplications
        }
        let manifest = HostManifest(path: executable, allowedOrigins: ["chrome-extension://\(Self.extensionID)/"])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .withoutEscapingSlashes]
        return try encoder.encode(manifest)
    }

    private func installedBrowserFolders() -> [URL] {
        Self.browserFolders
            .map { URL.applicationSupportDirectory.appending(path: $0, directoryHint: .isDirectory) }
            .filter { files.fileExists(atPath: $0.path) }
    }
}

enum BrowserExtensionInstallError: LocalizedError {
    case notInApplications

    var errorDescription: String? {
        "Move Personal Tools to your Applications folder and open it from there, then turn the extension on again."
    }
}
