import AppKit

/// Gates every tool behind device-owner authentication, and locks again after idle time,
/// sleep, screen lock or a user switch.
@MainActor
final class AppLock: ObservableObject {
    private static let idleTimeout: TimeInterval = 5 * 60
    private static let screenLockedNotification = Notification.Name("com.apple.screenIsLocked")

    @Published private(set) var isLocked: Bool
    @Published private(set) var requiresAuthentication: Bool
    @Published private(set) var failureMessage: String?

    private let authenticator: DeviceOwnerAuthenticator
    private let requirement: LockRequirementStore
    private var lastActivity = Date.distantPast
    /// Kept for the app's lifetime; the lock is never torn down before the process exits.
    private var lockTriggerObservers: [NSObjectProtocol] = []

    init(authenticator: DeviceOwnerAuthenticator, requirement: LockRequirementStore = KeychainLockRequirementStore()) {
        let requiresAuthentication = requirement.isLockRequired()
        self.authenticator = authenticator
        self.requirement = requirement
        self.requiresAuthentication = requiresAuthentication
        self.isLocked = requiresAuthentication
        observeLockTriggers()
    }

    func relockIfIdle() {
        guard !isLocked else { return }
        if Date().timeIntervalSince(lastActivity) > Self.idleTimeout { return lock() }
        lastActivity = Date()
    }

    func lock() {
        isLocked = requiresAuthentication
    }

    func unlock() async {
        guard isLocked else { return }
        guard await confirmOwner(reason: "unlock your 2FA codes") else { return }
        isLocked = false
        lastActivity = Date()
    }

    func requireAuthentication() {
        do {
            try requirement.setLockRequired(true)
            failureMessage = nil
        } catch {
            failureMessage = error.localizedDescription
        }
        // Locks for this session even if storing failed; a missing choice reads as "on" next launch anyway.
        requiresAuthentication = true
        lock()
    }

    /// Turning the lock off needs the owner too, or anyone at an unlocked Mac could do it.
    func stopRequiringAuthentication() async {
        guard await confirmOwner(reason: "turn off the Touch ID lock") else { return }
        do {
            try requirement.setLockRequired(false)
        } catch {
            failureMessage = error.localizedDescription
            return
        }
        requiresAuthentication = false
        isLocked = false
    }

    func confirmOwner(reason: String) async -> Bool {
        do {
            try await authenticator.authenticate(reason: reason)
            failureMessage = nil
            return true
        } catch {
            failureMessage = authenticator.userFacingMessage(for: error)
            return false
        }
    }

    private func observeLockTriggers() {
        let workspace = NSWorkspace.shared.notificationCenter
        let triggers: [(NotificationCenter, Notification.Name)] = [
            (workspace, NSWorkspace.willSleepNotification),
            (workspace, NSWorkspace.screensDidSleepNotification),
            (workspace, NSWorkspace.sessionDidResignActiveNotification),
            (DistributedNotificationCenter.default(), Self.screenLockedNotification),
        ]
        lockTriggerObservers = triggers.map { center, name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.lock() }
            }
        }
    }
}
