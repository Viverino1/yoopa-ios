import CoreLocation
import FirebaseAuth
import Observation
import UIKit

/// Owns location checks for the life of the process, including launches without a visible scene.
@Observable
@MainActor
final class ProximityRuntime {
    let locations = LocationUploadManager()
    let friends = FriendsManager()
    let proximity = ProximityMonitor()
    private(set) var user: FirebaseAuth.User?
    var accountError: String?

    private var authListener: Task<Void, Never>?
    private var heartbeat: Task<Void, Never>?
    private var refreshWork: BackgroundWork?
    private var lastRefreshAttempt = Date.distantPast
    private var foreground = false

    init() {
        locations.onSample = { [weak self] in
            self?.evaluate()
            self?.refreshFriends()
        }
        locations.onTrackingChanged = { [weak self] in self?.evaluate() }
        friends.onLocationsChanged = { [weak self] in self?.evaluate() }
        proximity.onPermissionsChanged = { [weak self] in self?.configureLocation() }
    }

    func start() {
        guard authListener == nil else { return }
        // A background launch may receive its queued Core Location fix before a SwiftUI view exists.
        applyAccount(Auth.auth().currentUser)
        authListener = Task { [weak self] in
            for await account in Auth.auth().authStateChanges {
                guard let self else { return }
                self.applyAccount(account)
            }
        }
        Task { await proximity.refreshPermissions() }
    }

    func setForeground(_ active: Bool) {
        foreground = active
        if active {
            locations.resumeLocationUpdates()
            refreshFriends(force: true)
            Task { await proximity.refreshPermissions() }
        }
        updateHeartbeat()
    }

    func pullToRefresh() async {
        guard let uid = user?.uid else { return }
        await friends.refreshLocations(uid: uid)
    }

    private func applyAccount(_ account: FirebaseAuth.User?) {
        let accepted = account.flatMap { candidate in
            candidate.providerData.contains { $0.providerID == "google.com" } ? candidate : nil
        }

        if user?.uid != accepted?.uid {
            refreshWork?.cancel()
            refreshWork = nil
            lastRefreshAttempt = .distantPast
            user = nil
            friends.reset()
            proximity.setAccount(accepted?.uid)
            user = accepted
            locations.setAccount(accepted?.uid)
            configureLocation()
            if let uid = accepted?.uid {
                if foreground { refreshFriends(force: true) }
                Task { await friends.publishProfilePhoto(uid: uid) }
            }
        } else {
            user = accepted
        }

        if account != nil && accepted == nil {
            do {
                try Auth.auth().signOut()
            } catch {
                accountError = error.localizedDescription
            }
        }
    }

    private func configureLocation() {
        locations.configureBackgroundLocation(user != nil && proximity.usesBackgroundLocation)
        updateHeartbeat()
    }

    private func updateHeartbeat() {
        guard user != nil, foreground || proximity.usesBackgroundLocation else {
            heartbeat?.cancel()
            heartbeat = nil
            return
        }
        guard heartbeat == nil else { return }
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(5))
                } catch {
                    return
                }
                guard let self else { return }
                self.evaluate()
                self.refreshFriends()
#if targetEnvironment(simulator)
                if self.foreground { self.locations.refreshSimulatedLocation() }
#endif
            }
        }
    }

    private func refreshFriends(force: Bool = false) {
        guard let uid = user?.uid, refreshWork == nil else { return }
        if !foreground {
            guard proximity.usesBackgroundLocation, locations.isUploadingLocation,
                  let own = locations.latestLocation, abs(own.timestamp.timeIntervalSinceNow) < 30 else { return }
        }
        guard force || Date.now.timeIntervalSince(lastRefreshAttempt) >= 5 else { return }
        lastRefreshAttempt = .now
        refreshWork = BackgroundWork(name: "Check friend proximity") { [weak self] in
            guard let self else { return }
            defer {
                if self.user?.uid == uid { self.refreshWork = nil }
            }
            await self.friends.refreshLocations(uid: uid)
            guard !Task.isCancelled, self.user?.uid == uid else { return }
            self.evaluate()
        }
    }

    private func evaluate() {
        proximity.update(friends: friends.friends, own: locations.latestLocation,
                         enabled: user != nil && locations.isUploadingLocation)
    }
}
