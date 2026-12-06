import AppKit
import Foundation

/// The same binary, started by the browser instead of by the user: it relays framed JSON between
/// the browser (stdin/stdout) and the running app (local socket). It holds no secrets itself.
enum NativeMessagingHost {
    private static let bundleID = "id.rezajuliandri.personaltools"
    private static let launchAttempts = 20
    private static let launchRetryDelay: useconds_t = 250_000

    /// Chrome passes the calling extension's origin as the first argument.
    static func isRequested(by arguments: [String]) -> Bool {
        arguments.dropFirst().first?.hasPrefix("chrome-extension://") == true
    }

    /// The browser already limits callers to the manifest's allowed origin; this checks it again
    /// here so a stale or edited host manifest can't widen who may ask.
    static func isFromOurExtension(_ arguments: [String]) -> Bool {
        arguments.dropFirst().first == "chrome-extension://\(BrowserExtensionInstaller.extensionID)/"
    }

    static func relayUntilBrowserCloses() -> Never {
        let input = FileHandle.standardInput
        let output = FileHandle.standardOutput
        guard isFromOurExtension(CommandLine.arguments), CodeSignature.wasLaunchedByBrowser() else {
            reply(failure: "Only a supported browser may use this.", to: output)
            exit(1)
        }
        while let request = try? MessageFrame.read(from: input.readExactly) {
            reply(with: forward(request), to: output)
        }
        exit(0)
    }

    private static func forward(_ request: Data) -> Data {
        do {
            let descriptor = try connectToApp()
            let connection = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            try connection.write(contentsOf: MessageFrame.encode(request))
            guard let answer = try MessageFrame.read(from: connection.readExactly) else {
                return failureMessage("Personal Tools closed the connection.")
            }
            return answer
        } catch {
            return failureMessage("Personal Tools didn't answer: \(error.localizedDescription)")
        }
    }

    /// Starts the app if it isn't running, then waits briefly for its socket.
    private static func connectToApp() throws -> Int32 {
        if let descriptor = try? LocalSocket.connectedDescriptor() { return descriptor }
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            NSWorkspace.shared.openApplication(at: appURL, configuration: .init())
        }
        for _ in 0..<launchAttempts {
            usleep(launchRetryDelay)
            if let descriptor = try? LocalSocket.connectedDescriptor() { return descriptor }
        }
        return try LocalSocket.connectedDescriptor()
    }

    private static func reply(with message: Data, to output: FileHandle) {
        guard let framed = try? MessageFrame.encode(message) else { return }
        try? output.write(contentsOf: framed)
    }

    private static func reply(failure: String, to output: FileHandle) {
        reply(with: failureMessage(failure), to: output)
    }

    private static func failureMessage(_ text: String) -> Data {
        (try? JSONEncoder().encode(BrowserReply.failure(text))) ?? Data()
    }
}
