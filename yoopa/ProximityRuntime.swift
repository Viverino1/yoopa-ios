import CoreLocation
import FirebaseAuth
import Observation
import UIKit

/// Owns location checks for the life of the process, including launches without a visible scene.
///
/// The loop: every location fix is uploaded to `locations/{uid}` as often as Firebase accepts it,
/// and each finished upload pulls every friend's latest location and re-evaluates proximity.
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
    private var refreshAgain = false
    private var lastRefresh = Date.distantPast
    private var foreground = false

    init() {
        locations.onSample = { [weak self] in self?.evaluate() }
        locations.onUploaded = { [weak self] in self?.refreshFriends(force: true) }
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
        evaluate()
    }

    private func applyAccount(_ account: FirebaseAuth.User?) {
        let accepted = account.flatMap { candidate in
            candidate.providerData.contains { $0.providerID == "google.com" } ? candidate : nil
        }

        if user?.uid != accepted?.uid {
            refreshWork?.cancel()
            refreshWork = nil
            lastRefresh = .distantPast
            user = nil
            friends.reset()
            proximity.setAccount(accepted?.uid)
            user = accepted
            locations.setAccount(accepted?.uid)
            configureLocation()
            if let uid = accepted?.uid {
                refreshFriends(force: true)
                Task { await friends.publishProfile(uid: uid) }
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

    /// Keeps uploads and pulls going even when the phone is stationary and Core Location goes quiet.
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
                    try await Task.sleep(for: .seconds(3))
                } catch {
                    return
                }
                guard let self else { return }
                self.locations.uploadLatestIfDue()
#if targetEnvironment(simulator)
                if self.foreground { self.locations.refreshSimulatedLocation() }
#endif
                // Pull even if the upload is failing, so friends' moves still show up.
                self.refreshFriends()
                self.evaluate()
            }
        }
    }

    private func refreshFriends(force: Bool = false) {
        guard let uid = user?.uid else { return }
        // A refresh that iOS cancelled in the background never reports back; replace it after 20 s.
        if refreshWork != nil, Date.now.timeIntervalSince(lastRefresh) > 20 {
            refreshWork?.cancel()
            refreshWork = nil
        }
        guard refreshWork == nil else {
            if force { refreshAgain = true }
            return
        }
        guard force || Date.now.timeIntervalSince(lastRefresh) >= 3 else { return }
        lastRefresh = .now
        refreshWork = BackgroundWork(name: "Pull friend locations") { [weak self] in
            guard let self else { return }
            await self.friends.refreshLocations(uid: uid)
            guard self.user?.uid == uid else { return }
            self.refreshWork = nil
            self.evaluate()
            if self.refreshAgain {
                self.refreshAgain = false
                self.refreshFriends(force: true)
            }
        }
    }

    private func evaluate() {
        // Until the first pull lands the friend list is empty, which would end a hangout restored from disk.
        guard friends.hasLoaded || user == nil else { return }
        proximity.update(friends: friends.friends, own: locations.latestLocation,
                         enabled: user != nil && locations.isUploadingLocation)
    }
}
