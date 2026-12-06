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
    let events = EventsManager()
    let presence = EventPresence()
    private(set) var user: FirebaseAuth.User?
    var accountError: String?

    private var authListener: Task<Void, Never>?
    private var heartbeat: Task<Void, Never>?
    private var refreshWork: BackgroundWork?
    private var refreshAgain = false
    private var lastRefresh = Date.distantPast
    private var eventsWork: BackgroundWork?
    private var lastEventsRefresh = Date.distantPast
    private var attendanceWork: [String: BackgroundWork] = [:]

    init() {
        locations.onSample = { [weak self] in
            guard let self else { return }
            self.refreshFriends()
            self.refreshEvents()
            self.evaluate()
        }
        locations.onUploaded = { [weak self] in self?.refreshFriends(force: true) }
        locations.onTrackingChanged = { [weak self] in self?.evaluate() }
        friends.onLocationsChanged = { [weak self] in self?.evaluate() }
        proximity.onPermissionsChanged = { [weak self] in self?.configureLocation() }
        events.onEventsChanged = { [weak self] in self?.evaluate() }
        presence.onNotify = { [weak self] title, body in self?.proximity.notify(title: title, body: body) }
        presence.onAttendance = { [weak self] eventID, seconds, present in
            self?.uploadAttendance(eventID: eventID, seconds: seconds, present: present)
        }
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
        if active {
            proximity.refreshBreakStatus()
            locations.resumeLocationUpdates()
            refreshFriends(force: true)
            refreshEvents(force: true)
            Task { await proximity.refreshPermissions() }
        }
        updateHeartbeat()
    }

    func pullToRefresh() async {
        guard let uid = user?.uid else { return }
        async let friendsPull: Void = friends.refreshLocations(uid: uid)
        async let eventsPull: Void = events.refresh(uid: uid)
        _ = await (friendsPull, eventsPull)
        lastEventsRefresh = .now
        evaluate()
    }

    private func applyAccount(_ account: FirebaseAuth.User?) {
        let accepted = account.flatMap { candidate in
            candidate.providerData.contains { $0.providerID == "google.com" } ? candidate : nil
        }

        if user?.uid != accepted?.uid {
            refreshWork?.cancel()
            refreshWork = nil
            eventsWork?.cancel()
            eventsWork = nil
            attendanceWork.values.forEach { $0.cancel() }
            attendanceWork = [:]
            refreshAgain = false
            lastRefresh = .distantPast
            lastEventsRefresh = .distantPast
            user = nil
            friends.reset()
            events.reset()
            presence.setAccount(accepted?.uid)
            proximity.setAccount(accepted?.uid)
            user = accepted
            locations.setAccount(accepted?.uid)
            configureLocation()
            if let uid = accepted?.uid {
                refreshFriends(force: true)
                refreshEvents(force: true)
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
        // Sharing is the whole app, so it runs in the background whenever someone is signed in.
        locations.configureBackgroundLocation(user != nil)
        updateHeartbeat()
    }

    /// Keeps uploads and pulls going even when the phone is stationary and Core Location goes quiet.
    /// Background location keeps the process running while locked, so this loop runs in the pocket too.
    private func updateHeartbeat() {
        guard user != nil else {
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
                self.locations.refreshSimulatedLocation()
#endif
                // Pull even if the upload is failing, so friends' moves still show up.
                self.refreshFriends()
                self.refreshEvents()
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
            guard !Task.isCancelled, self.user?.uid == uid else { return }
            self.refreshWork = nil
            self.evaluate()
            if self.refreshAgain {
                self.refreshAgain = false
                self.refreshFriends(force: true)
            }
        }
    }

    /// Events change rarely: pull them every minute, and right away on launch, foreground and pull-to-refresh.
    private func refreshEvents(force: Bool = false) {
        guard let uid = user?.uid else { return }
        if eventsWork != nil, Date.now.timeIntervalSince(lastEventsRefresh) > 60 {
            eventsWork?.cancel()
            eventsWork = nil
        }
        guard eventsWork == nil, force || Date.now.timeIntervalSince(lastEventsRefresh) >= 60 else { return }
        lastEventsRefresh = .now
        eventsWork = BackgroundWork(name: "Pull events") { [weak self] in
            guard let self else { return }
            await self.events.refresh(uid: uid)
            guard !Task.isCancelled, self.user?.uid == uid else { return }
            self.eventsWork = nil
            self.evaluate()
        }
    }

    private func uploadAttendance(eventID: String, seconds: Double, present: Bool) {
        guard let uid = user?.uid else { return }
        attendanceWork[eventID]?.cancel()
        attendanceWork[eventID] = BackgroundWork(name: "Upload attendance") { [weak self] in
            guard let self else { return }
            await self.events.uploadAttendance(eventID: eventID, seconds: seconds, present: present, uid: uid)
            self.attendanceWork[eventID] = nil
        }
    }

    private func evaluate() {
        proximity.refreshBreakStatus()
        let enabled = user != nil && locations.isUploadingLocation
        if events.hasLoaded || user == nil {
            presence.update(events: events.events, own: locations.latestLocation, enabled: enabled)
            proximity.atEvent = !presence.presentIDs.isEmpty
        }
        // Until the first pull lands the friend list is empty, which would end a hangout restored from disk.
        guard friends.hasLoaded || user == nil else { return }
        proximity.update(friends: friends.friends, own: locations.latestLocation, enabled: enabled)
    }
}
