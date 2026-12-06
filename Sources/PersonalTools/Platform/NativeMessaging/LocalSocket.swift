import Darwin
import Foundation

struct LocalSocketError: LocalizedError {
    let operation: String
    let code: Int32

    var errorDescription: String? { "\(operation) failed: \(String(cString: strerror(code)))" }

    static func last(_ operation: String) -> LocalSocketError {
        LocalSocketError(operation: operation, code: errno)
    }
}

/// A Unix domain socket in the per-user temporary folder (mode 0700, owned by this user).
/// Both ends check the other's code signature: the server before reading a request, the
/// helper before sending the tab's address, so a stand-in listening on the path gets nothing.
enum LocalSocket {
    private static let filename = "id.rezajuliandri.personaltools.browser.sock"
    private static let receiveTimeout = timeval(tv_sec: 30, tv_usec: 0)

    static var path: String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        return String(cString: buffer) + filename
    }

    static func listeningDescriptor() throws -> Int32 {
        let descriptor = try boundDescriptor(at: path)
        guard chmod(path, 0o600) == 0, listen(descriptor, 8) == 0 else {
            close(descriptor)
            throw LocalSocketError.last("listen")
        }
        return descriptor
    }

    static func connectedDescriptor() throws -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw LocalSocketError.last("socket") }
        let status = withAddress(of: path) { connect(descriptor, $0, $1) }
        guard status == 0 else {
            close(descriptor)
            throw LocalSocketError.last("connect")
        }
        guard let token = peerAuditToken(of: descriptor), CodeSignature.isThisApp(auditToken: token) else {
            close(descriptor)
            throw LocalSocketError(operation: "verify Personal Tools", code: EPERM)
        }
        limitWaiting(on: descriptor)
        return descriptor
    }

    /// Identifies the socket file now at `path`, so a stopping server only removes its own.
    static func fileIdentity() -> (device: dev_t, inode: ino_t)? {
        var fileStatus = stat()
        guard lstat(path, &fileStatus) == 0 else { return nil }
        return (fileStatus.st_dev, fileStatus.st_ino)
    }

    /// Replies wait on Touch ID, so the timeout is generous but finite.
    static func limitWaiting(on descriptor: Int32) {
        var timeout = receiveTimeout
        setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var noSignal: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, socklen_t(MemoryLayout<Int32>.size))
    }

    static func peerAuditToken(of descriptor: Int32) -> audit_token_t? {
        var token = audit_token_t()
        var size = socklen_t(MemoryLayout<audit_token_t>.size)
        return getsockopt(descriptor, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0 ? token : nil
    }

    private static func boundDescriptor(at path: String) throws -> Int32 {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw LocalSocketError.last("socket") }
        unlink(path) // a stale socket from a previous run
        let status = withAddress(of: path) { bind(descriptor, $0, $1) }
        guard status == 0 else {
            close(descriptor)
            throw LocalSocketError.last("bind")
        }
        return descriptor
    }

    private static func withAddress(
        of path: String,
        _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32
    ) -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard path.utf8.count < capacity else { return -1 }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: path.utf8)
        }
        let length = socklen_t(MemoryLayout<sockaddr_un>.size)
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, length) }
        }
    }
}
