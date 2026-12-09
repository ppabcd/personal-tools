import AppKit
import Foundation

/// Checks GitHub for a newer release at launch and then once a day and offers it; installing always waits
/// for the owner to choose it (from the notification or the settings menu).
@MainActor
final class AppUpdater: ObservableObject {
    enum Status: Equatable {
        case idle
        case installing
        case failed(String)
    }

    private static let checkInterval = Duration.seconds(24 * 60 * 60)
    private static let announcedPreference = "announcedUpdateVersion"

    @Published private(set) var available: LatestRelease?
    @Published private(set) var status = Status.idle

    private let preferences: UserDefaults
    private let session = URLSession(configuration: .ephemeral)
    private var schedule: Task<Void, Never>?
    /// Told about a newly found release once, so it can show a notification.
    var onFound: ((LatestRelease) -> Void)?

    init(preferences: UserDefaults = .standard) {
        self.preferences = preferences
    }

    func startChecking() {
        guard schedule == nil, AppVersion.running != nil else { return }
        schedule = Task { [weak self] in
            while !Task.isCancelled {
                await self?.checkNow()
                try? await Task.sleep(for: Self.checkInterval)
            }
        }
    }

    func checkNow() async {
        do {
            guard let latest = try await LatestRelease.fetch(using: session),
                  let running = AppVersion.running, latest.version > running
            else { return available = nil }
            available = latest
            announceOnce(latest)
        } catch {
            NSLog("Update check failed: \(error.localizedDescription)")
        }
    }

    func installAvailable() {
        guard let available, status != .installing else { return }
        status = .installing
        Task {
            do {
                try await UpdateInstaller(session: session).install(available)
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }

    func openReleaseNotes() {
        guard let available else { return }
        NSWorkspace.shared.open(available.notesURL)
    }

    private func announceOnce(_ release: LatestRelease) {
        guard preferences.string(forKey: Self.announcedPreference) != release.version.description else { return }
        preferences.set(release.version.description, forKey: Self.announcedPreference)
        onFound?(release)
    }
}
