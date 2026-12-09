import AppKit
import CryptoKit

/// Holds a WebSocket open to the owner's relay Worker and turns each sealed delivery into an
/// `EmailCode`. Reconnects with backoff, and right away after the Mac wakes up.
@MainActor
final class EmailCodeFeed: ObservableObject {
    enum ConnectionState: Equatable {
        case notConfigured
        case connecting
        case connected
        case offline(String)
    }

    private struct RelayLink {
        let socket: URLSessionWebSocketTask
        let privateKey: Curve25519.KeyAgreement.PrivateKey
        let config: EmailRelayConfig
    }

    private static let initialReconnectDelay: TimeInterval = 1
    private static let maxReconnectDelay: TimeInterval = 60
    private static let tickInterval: TimeInterval = 25
    /// On reconnect the relay replays codes still pending; only genuinely new ones get a notification.
    private static let freshDeliveryWindow: TimeInterval = 60
    private static let maximumListedCodes = 50

    @Published private(set) var codes: [EmailCode] = []
    @Published private(set) var state = ConnectionState.notConfigured
    @Published private(set) var relayAddress: String?

    private let vault: EmailRelayConfigVault
    private let notifier: CodeNotifier
    private let session = URLSession(configuration: .ephemeral)
    private var link: RelayLink?
    private var usedCodeIDs: Set<String> = []
    private var reconnectDelay = EmailCodeFeed.initialReconnectDelay
    private var reconnectTask: Task<Void, Never>?
    /// Kept for the app's lifetime, like the feed itself.
    private var tickTimer: Timer?
    /// Bank receipts (version 3 envelopes) go here instead of the code list.
    var onTransactionDelivery: ((RelayDelivery, EmailRelayConfig) -> Void)?
    private var wakeObserver: NSObjectProtocol?

    init(vault: EmailRelayConfigVault, notifier: CodeNotifier) {
        self.vault = vault
        self.notifier = notifier
        notifier.onUsed = { [weak self] codeID in self?.markUsed(codeID: codeID) }
        startTicking()
        observeWake()
    }

    func start() {
        do {
            guard let config = try vault.load() else { return state = .notConfigured }
            relayAddress = config.relayAddress
            try connect(using: config)
        } catch {
            state = .offline(error.localizedDescription)
        }
    }

    func adopt(_ config: EmailRelayConfig) throws {
        try vault.save(config)
        disconnect()
        start()
    }

    func forget() throws {
        disconnect()
        try vault.delete()
        notifier.withdraw(codes.map(\.id))
        codes = []
        relayAddress = nil
        state = .notConfigured
    }

    func currentConfig() throws -> EmailRelayConfig? {
        try vault.load()
    }

    /// Keeps an updated config (e.g. the transaction address after an update) without reconnecting.
    func remember(_ config: EmailRelayConfig) throws {
        try vault.save(config)
    }

    func markUsed(_ emailCode: EmailCode) {
        markUsed(codeID: emailCode.id)
    }

    /// A used code leaves the list and Notification Center, and isn't shown again on reconnect.
    func markUsed(codeID: String) {
        usedCodeIDs.insert(codeID)
        codes.removeAll { $0.id == codeID }
        notifier.withdraw([codeID])
    }

    func activeCodes(at date: Date) -> [EmailCode] {
        codes.filter { $0.isActive(at: date) }
    }

    func requestNotificationPermission() async -> Bool {
        await notifier.requestPermission()
    }

    // MARK: Connection

    private func connect(using config: EmailRelayConfig) throws {
        let privateKey = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: config.privateKeyRaw)
        var request = URLRequest(url: config.workerURL.appending(path: "v1/stream"))
        request.setValue("Bearer \(config.deviceToken)", forHTTPHeaderField: "Authorization")
        let socket = session.webSocketTask(with: request)
        link = RelayLink(socket: socket, privateKey: privateKey, config: config)
        state = .connecting
        socket.resume()
        listen(on: socket)
        confirmAlive(socket)
    }

    private func listen(on socket: URLSessionWebSocketTask) {
        socket.receive { [weak self] result in
            Task { @MainActor in self?.receive(result, on: socket) }
        }
    }

    private func receive(_ result: Result<URLSessionWebSocketTask.Message, Error>, on socket: URLSessionWebSocketTask) {
        guard link?.socket === socket else { return }
        switch result {
        case .success(let message):
            markConnected()
            accept(message)
            listen(on: socket)
        case .failure(let error):
            connectionLost(error)
        }
    }

    private func confirmAlive(_ socket: URLSessionWebSocketTask) {
        socket.sendPing { [weak self] error in
            Task { @MainActor in self?.pingAnswered(error, on: socket) }
        }
    }

    private func pingAnswered(_ error: Error?, on socket: URLSessionWebSocketTask) {
        guard link?.socket === socket else { return }
        if let error { return connectionLost(error) }
        markConnected()
    }

    private func markConnected() {
        state = .connected
        reconnectDelay = Self.initialReconnectDelay
    }

    private func connectionLost(_ error: Error) {
        state = .offline(error.localizedDescription)
        tearDownLink()
        scheduleReconnect()
    }

    private func scheduleReconnect() {
        reconnectTask?.cancel()
        let delay = reconnectDelay
        reconnectDelay = min(reconnectDelay * 2, Self.maxReconnectDelay)
        reconnectTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay))
            } catch {
                return // cancelled: a newer connection attempt replaced this one
            }
            self?.start()
        }
    }

    private func disconnect() {
        reconnectTask?.cancel()
        tearDownLink()
        reconnectDelay = Self.initialReconnectDelay
    }

    private func tearDownLink() {
        link?.socket.cancel(with: .goingAway, reason: nil)
        link = nil
    }

    // MARK: Deliveries

    private func accept(_ message: URLSessionWebSocketTask.Message) {
        guard case .string(let text) = message, let link else { return }
        do {
            let delivery = try JSONDecoder().decode(RelayDelivery.self, from: Data(text.utf8))
            if delivery.envelope.version == TransactionCipher.envelopeVersion {
                onTransactionDelivery?(delivery, link.config)
                return
            }
            let contents = try EmailCodeCipher.open(delivery.envelope, with: link.privateKey)
            add(EmailCode(delivery: delivery, contents: contents))
        } catch {
            NSLog("Skipped a relay message: \(error.localizedDescription)")
        }
    }

    private func add(_ emailCode: EmailCode) {
        guard !usedCodeIDs.contains(emailCode.id), !codes.contains(where: { $0.id == emailCode.id }) else { return }
        codes.insert(emailCode, at: 0)
        // The Worker keeps at most this many too; the cap only matters if that limit were bypassed.
        if codes.count > Self.maximumListedCodes { codes.removeLast(codes.count - Self.maximumListedCodes) }
        guard Date().timeIntervalSince(emailCode.receivedAt) < Self.freshDeliveryWindow else { return }
        notifier.announce(emailCode)
    }

    // MARK: Housekeeping

    private func startTicking() {
        tickTimer = Timer.scheduledTimer(withTimeInterval: Self.tickInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    /// Pings keep idle connections from being dropped silently; expired codes are cleared away.
    private func tick() {
        if let socket = link?.socket { confirmAlive(socket) }
        let now = Date()
        let expired = codes.filter { !$0.isActive(at: now) }
        guard !expired.isEmpty else { return }
        codes.removeAll { !$0.isActive(at: now) }
        notifier.withdraw(expired.map(\.id))
    }

    private func observeWake() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reconnectAfterWake() }
        }
    }

    private func reconnectAfterWake() {
        guard state != .notConfigured else { return }
        disconnect()
        start()
    }
}

#if DEBUG
extension EmailCodeFeed {
    /// README screenshots only: shows sample codes without a relay, a Keychain read or a notification.
    func showSampleCodes(_ samples: [EmailCode], relayAddress: String) {
        codes = samples
        self.relayAddress = relayAddress
        state = .connected
    }
}
#endif
