import AppKit
import Foundation
import Security

/// Downloads a release, proves it is ours, and swaps it in for the running app.
/// Order matters: nothing from the download is opened before its signature checks out.
struct UpdateInstaller {
    private static let maximumDownloadBytes = 64 * 1024 * 1024
    private static let appName = "PersonalTools.app"

    let session: URLSession

    /// Prepares the new app next to the current one, then quits so a small script can swap them.
    @MainActor
    func install(_ release: LatestRelease) async throws {
        let currentApp = try replaceableAppLocation()
        let workFolder = try FileManager.default.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: currentApp, create: true
        )
        let diskImage = workFolder.appending(path: "update.dmg")
        let diskImageBytes = try await download(release.diskImageURL)
        let signatureText = String(decoding: try await download(release.signatureURL), as: UTF8.self)
        guard ReleaseSigningKey.isValidSignature(signatureText, of: diskImageBytes) else { throw UpdateError.badSignature }
        try diskImageBytes.write(to: diskImage)
        let newApp = try copyApp(outOf: diskImage, into: workFolder)
        try checkContents(of: newApp, expecting: release.version)
        try swapWhenQuit(replacing: currentApp, with: newApp)
        NSApp.terminate(nil)
    }

    private func download(_ url: URL) async throws -> Data {
        let (body, response) = try await session.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.unavailable }
        guard body.count <= Self.maximumDownloadBytes else { throw UpdateError.tooLarge }
        return body
    }

    /// The app must live somewhere it can be replaced: not a disk image, not a translocated copy.
    private func replaceableAppLocation() throws -> URL {
        let current = Bundle.main.bundleURL
        let path = current.path
        guard current.pathExtension == "app", !path.hasPrefix("/Volumes/"), !path.contains("/AppTranslocation/") else {
            throw UpdateError.cannotReplace("move Personal Tools to your Applications folder first.")
        }
        guard FileManager.default.isWritableFile(atPath: current.deletingLastPathComponent().path) else {
            throw UpdateError.cannotReplace("the folder holding Personal Tools isn't writable.")
        }
        return current
    }

    private func copyApp(outOf diskImage: URL, into workFolder: URL) throws -> URL {
        let mountPoint = workFolder.appending(path: "mount", directoryHint: .isDirectory)
        let newApp = workFolder.appending(path: Self.appName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: true)
        try Self.invokeSystemTool("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mountPoint.path, diskImage.path])
        defer { try? Self.invokeSystemTool("/usr/bin/hdiutil", ["detach", "-force", mountPoint.path]) }
        try Self.invokeSystemTool("/usr/bin/ditto", [mountPoint.appending(path: Self.appName).path, newApp.path])
        return newApp
    }

    /// Same app, the version the release says, and an intact code signature.
    private func checkContents(of newApp: URL, expecting version: AppVersion) throws {
        guard let bundle = Bundle(url: newApp), bundle.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw UpdateError.unexpectedContents("a different app")
        }
        let bundledVersion = (bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(AppVersion.init)
        guard bundledVersion == version, let running = AppVersion.running, version > running else {
            throw UpdateError.unexpectedContents("not the newer version")
        }
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(newApp as CFURL, [], &staticCode) == errSecSuccess, let staticCode,
              SecStaticCodeCheckValidity(staticCode, SecCSFlags(rawValue: kSecCSCheckAllArchitectures), nil) == errSecSuccess
        else { throw UpdateError.unexpectedContents("a broken code signature") }
    }

    /// Waits for this process to exit, moves the new app into place and opens it. Paths and the
    /// process id are passed as arguments, never spliced into the script text.
    private func swapWhenQuit(replacing currentApp: URL, with newApp: URL) throws {
        // If the new app can't be moved in, the old one goes back: there is always an app to open.
        let script = """
        while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
        if mv "$2" "$2.replaced"; then
          if mv "$3" "$2"; then rm -rf "$2.replaced"; else mv "$2.replaced" "$2"; fi
        fi
        rm -rf "$4"
        open "$2"
        """
        let swapper = Process()
        swapper.executableURL = URL(filePath: "/bin/sh")
        let workFolder = newApp.deletingLastPathComponent().path
        swapper.arguments = ["-c", script, "swap", String(getpid()), currentApp.path, newApp.path, workFolder]
        try swapper.run()
    }

    private static func invokeSystemTool(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw UpdateError.unexpectedContents("\(URL(filePath: tool).lastPathComponent) failed")
        }
    }
}
