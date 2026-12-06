import Darwin
import Foundation

/// Inside the app: accepts connections from the native messaging host on the local socket,
/// refuses any peer that isn't this same signed app, and answers one framed request per connection.
final class BrowserRequestServer: @unchecked Sendable {
    typealias Responder = @Sendable (Data) async -> Data

    private let responder: Responder
    private let stateLock = NSLock()
    private var listener: Int32 = -1
    private var isStopped = false
    private var boundFile: (device: dev_t, inode: ino_t)?

    init(responder: @escaping Responder) {
        self.responder = responder
    }

    func start() throws {
        listener = try LocalSocket.listeningDescriptor()
        boundFile = LocalSocket.fileIdentity()
        let thread = Thread { [weak self] in self?.acceptForever() }
        thread.name = "Browser request server"
        thread.start()
    }

    /// Closing the listener makes the blocked accept() return, which ends the loop.
    func stop() {
        stateLock.withLock { isStopped = true }
        close(listener)
        // Another instance may have bound the path since; only our own socket file goes.
        if let boundFile, let current = LocalSocket.fileIdentity(),
           current.device == boundFile.device, current.inode == boundFile.inode {
            unlink(LocalSocket.path)
        }
    }

    private func acceptForever() {
        while !stateLock.withLock({ isStopped }) {
            let client = accept(listener, nil, nil)
            if client >= 0 { admit(client) }
        }
    }

    private func admit(_ client: Int32) {
        LocalSocket.limitWaiting(on: client)
        guard let token = LocalSocket.peerAuditToken(of: client), CodeSignature.isThisApp(auditToken: token) else {
            NSLog("Refused a browser-bridge connection from an unrecognised process")
            close(client)
            return
        }
        Task { await self.answer(client) }
    }

    private func answer(_ client: Int32) async {
        let connection = FileHandle(fileDescriptor: client, closeOnDealloc: true)
        do {
            guard let request = try MessageFrame.read(from: connection.readExactly) else { return }
            try connection.write(contentsOf: MessageFrame.encode(await responder(request)))
        } catch {
            NSLog("Browser request failed: \(error.localizedDescription)")
        }
    }
}
