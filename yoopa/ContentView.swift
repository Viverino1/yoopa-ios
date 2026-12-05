import SwiftUI
import ClerkKit
import ClerkKitUI
import CoreLocation
import CloudKit
import UserNotifications
import Observation
import FamilyControls
import ManagedSettings
import ActivityKit
import CoreImage.CIFilterBuiltins
import UIKit

struct CachedFriendProfile: Codable {
    let name: String
    let imageURL: URL?
    let email: String?
}

private struct SharedLocation: Codable {
    let latitude: Double
    let longitude: Double
    let accuracy: Double
    let updatedAt: Double
}

private struct SharingSnapshot: Decodable {
    struct Connection: Decodable {
        let id: UUID
        let userID: String
        let location: SharedLocation?
        let locationPaused: Bool?
    }
    let friends: [Connection]
}

private struct SharingInvite: Decodable {
    let token: UUID
}

private enum SharingError: LocalizedError {
    case missingEndpoint
    case signedOut
    case rejected(Int)

    var errorDescription: String? {
        switch self {
        case .missingEndpoint: "Set the HTTPS sharing backend URL for this device."
        case .signedOut: "Sign in to use sharing."
        case .rejected(let status): "Sharing request failed (HTTP \(status))."
        }
    }
}

@Observable
@MainActor
final class ProximityManager: NSObject, CLLocationManagerDelegate, UNUserNotificationCenterDelegate {
    private(set) var myCode: String?
    private(set) var friends: [String] = []
    private var connectionIDs: [String: UUID] = [:]
    private var connectionGeneration = UUID()
    private var isSyncingConnections = false
    private var pausedFriends: Set<String> = []
    private var friendLocations: [String: SharedLocation] = [:]
    private var locationIntentTask: Task<Void, Never>?
    private(set) var isRemovingFriend = false
    private(set) var removalError: String?
    private(set) var friendProfiles: [String: CachedFriendProfile] = [:]
    private(set) var profileStatus = ""
    private static let profileServiceURL: URL? = {
        if let value = Bundle.main.object(forInfoDictionaryKey: "YoopaProfileServiceURL") as? String,
           let url = URL(string: value), url.scheme == "https", url.host != nil {
            return url
        }
#if DEBUG && targetEnvironment(simulator)
        return URL(string: "http://127.0.0.1:8000")
#else
        return nil
#endif
    }()
    private(set) var nearbyCount = 0
    private var lastInviteAttempt = Date.distantPast
    private var lastLocationPoll = Date.distantPast
    private var lastActivityUpdate = Date.distantPast
    var status = "Sign in to share your location."
    private var accountGeneration = UUID()
    private var trackingGeneration = UUID()

    private func accountKey(_ key: String, for account: String) -> String {
        "\(key).\(account)"
    }
    var locationDiagnostic = "Waiting for a location."
    var coordinatesDiagnostic = "This phone: waiting for coordinates."
    var isSharing = false
    private(set) var outgoingInvite: UUID?
    private(set) var incomingInvite: UUID?
    private(set) var inviteMessage = ""
    private(set) var isUpdatingInvite = false
    private let locationManager = CLLocationManager()
    private let shieldStore = ManagedSettingsStore()
    private var allowedApps = (UserDefaults.standard.data(forKey: "allowedApps").flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) }) ?? FamilyActivitySelection()
    var isPickerPresented = false
    var appSelectionDraft = FamilyActivitySelection()
    var shieldMessage = "Choose at least one app to keep available before shielding can start."
    private var timer: Timer?
    private var isChecking = false
    private var lastUploadedLocationDate: Date?
    private var lastRefreshRequest = Date.distantPast
    private var wasNearby: Bool?
    private var requestedAlways = false
    private var readings: [String: FriendReading] = [:]

    private struct FriendReading {
        var samples: [Double] = []
        var sampleKey = ""
        var pending: Bool?
        var count = 0
        var nearby: Bool?
        var updatedAt = Date.distantPast
        var distance = 0.0
    }

    override init() {
        super.init()
        shieldStore.shield.applicationCategories = nil
        if !allowedApps.applicationTokens.isEmpty {
            shieldMessage = "Saved apps will stay available when your friend is nearby."
        }
        locationManager.delegate = self
        UNUserNotificationCenter.current().delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.showsBackgroundLocationIndicator = false
    }

    func setAccount(_ account: String?) {
        guard account != myCode else { return }
        accountGeneration = UUID()
        stopTracking()
        myCode = account
        lastUploadedLocationDate = nil
        friends = []
        connectionIDs = [:]
        pausedFriends = []
        friendLocations = [:]
        connectionGeneration = UUID()
        removalError = nil
        isRemovingFriend = false
        friendProfiles = [:]
        profileStatus = ""
        lastInviteAttempt = .distantPast
        outgoingInvite = nil
        isUpdatingInvite = false
        inviteMessage = ""
        guard let account else {
            status = "Sign in to share your location."
            return
        }
        Task { await clearLegacyPublicLocation(for: account) }
        if let data = UserDefaults.standard.data(forKey: accountKey("clerkProfiles", for: account)),
           let cached = try? JSONDecoder().decode([String: CachedFriendProfile].self, from: data) {
            friendProfiles = cached
        }
        status = "Checking your connections…"
    }

    private func clearLegacyPublicLocation(for account: String) async {
        let key = accountKey("removedPublicLocation", for: account)
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let legacyDatabase = CKContainer.default().publicCloudDatabase
        let ids = [account, UserDefaults.standard.string(forKey: "myCode")].compactMap { $0 }
        do {
            for id in Set(ids) {
                do {
                    let recordID = CKRecord.ID(recordName: id)
                    let record = try await legacyDatabase.record(for: recordID)
                    if record.recordType == "FriendLocation" {
                        _ = try await legacyDatabase.deleteRecord(withID: recordID)
                    }
                } catch let error as CKError where error.code == .unknownItem {
                    continue
                }
            }
            UserDefaults.standard.set(true, forKey: key)
        } catch {
            guard myCode == account else { return }
            profileStatus = "Legacy public CloudKit record could not be removed: \(error.localizedDescription)"
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func resumeInForeground() {
        updateShield(nearby: isSharing && wasNearby == true)
        guard isSharing else { return }
        if locationManager.authorizationStatus == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        } else {
            beginUpdatesIfAuthorized()
            requestAlwaysIfNeeded()
        }
    }

    var inviteURL: URL? {
        outgoingInvite.flatMap { URL(string: "yoopa://invite/\($0.uuidString)") }
    }

    func openInvite(_ url: URL) {
        guard url.scheme == "yoopa", url.host == "invite",
              url.pathComponents.count == 2, let token = UUID(uuidString: url.lastPathComponent) else { return }
        guard !isUpdatingInvite else { return }
        incomingInvite = token
    }

    func dismissInvite() {
        guard !isUpdatingInvite else { return }
        incomingInvite = nil
    }

    private func sharingRequest(
        _ path: [String], method: String = "GET", body: Data? = nil, includeLocations: Bool = false
    ) async throws -> Data {
        guard let endpoint = Self.profileServiceURL else { throw SharingError.missingEndpoint }
        guard let account = myCode, Clerk.shared.user?.id == account,
              let token = try await Clerk.shared.auth.getToken(), myCode == account else {
            throw SharingError.signedOut
        }
        let url = path.reduce(endpoint.appending(path: "sharing")) { $0.appending(path: $1) }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if includeLocations { components?.queryItems = [URLQueryItem(name: "locations", value: "true")] }
        var request = URLRequest(url: components?.url ?? url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw SharingError.rejected(status) }
        return data
    }

    func refreshInvite() async {
        guard myCode != nil, !isUpdatingInvite,
              Date().timeIntervalSince(lastInviteAttempt) >= (outgoingInvite == nil ? 5 : 60) else { return }
        lastInviteAttempt = Date()
        let generation = accountGeneration
        isUpdatingInvite = true
        defer { if accountGeneration == generation { isUpdatingInvite = false } }
        do {
            let data = try await sharingRequest(["invite"], method: "POST")
            guard accountGeneration == generation else { return }
            outgoingInvite = try JSONDecoder().decode(SharingInvite.self, from: data).token
            inviteMessage = "Invite ready."
        } catch {
            guard !Task.isCancelled, accountGeneration == generation else { return }
            inviteMessage = error.localizedDescription
        }
    }

    func acceptInvite(_ token: UUID) async {
        guard let account = myCode, !isUpdatingInvite else { return }
        let generation = accountGeneration
        isUpdatingInvite = true
        defer {
            if accountGeneration == generation {
                isUpdatingInvite = false
                incomingInvite = nil
            }
        }
        do {
            _ = try await sharingRequest(["invite", token.uuidString, "accept"], method: "POST")
            guard accountGeneration == generation else { return }
            UserDefaults.standard.set(true, forKey: accountKey("sharingEnabled", for: account))
            try await syncConnections()
            guard accountGeneration == generation else { return }
            start()
            inviteMessage = "Invite accepted."
        } catch {
            guard accountGeneration == generation else { return }
            inviteMessage = "Could not accept invite: \(error.localizedDescription)"
        }
    }

    func syncConnections() async throws {
        guard let account = myCode, !isRemovingFriend, !isSyncingConnections, !isChecking else { return }
        let generation = connectionGeneration
        isSyncingConnections = true
        defer { isSyncingConnections = false }
        let data = try await sharingRequest(["state"], includeLocations: true)
        guard !Task.isCancelled, connectionGeneration == generation, myCode == account else { return }
        applyConnections(try JSONDecoder().decode(SharingSnapshot.self, from: data))
    }

    private func applyConnections(_ snapshot: SharingSnapshot) {
        guard let account = myCode else { return }
        let previouslyPaused = pausedFriends
        pausedFriends = Set(snapshot.friends.filter { $0.locationPaused == true }.map(\.userID))
        friendLocations = Dictionary(uniqueKeysWithValues: snapshot.friends.compactMap { friend in
            guard friend.locationPaused != true, let location = friend.location else { return nil }
            return (friend.userID, location)
        })
        readings = readings.filter { friendLocations[$0.key] != nil }
        let previousConnections = connectionIDs
        let newConnections = Dictionary(uniqueKeysWithValues: snapshot.friends.map { ($0.userID, $0.id) })
        guard previousConnections != newConnections else {
            if previouslyPaused != pausedFriends { updateProximity() }
            return
        }
        connectionIDs = newConnections
        friends = snapshot.friends.map(\.userID)
        readings = readings.filter { newConnections[$0.key] == previousConnections[$0.key] }
        if friends.isEmpty {
            stopTracking()
            status = "Invite a friend to share your location."
        } else if UserDefaults.standard.object(forKey: accountKey("sharingEnabled", for: account)) as? Bool != false {
            start()
        }
        if newConnections.contains(where: { previousConnections[$0.key] != $0.value }) {
            lastInviteAttempt = .distantPast
        }
        updateProximity()
    }

    func refreshFriendProfiles(using clerk: Clerk) async {
        guard let account = myCode, !friends.isEmpty, clerk.user?.id == account else { return }
        guard let endpoint = Self.profileServiceURL else {
            profileStatus = "Clerk profile service URL is not configured."
            return
        }

        let generation = accountGeneration
        let ids = friends
        do {
            guard let token = try await clerk.auth.getToken() else { return }
            guard !Task.isCancelled, accountGeneration == generation else { return }
            profileStatus = "Refreshing Clerk profiles…"
            var unavailable = 0
            for id in ids {
                var request = URLRequest(url: endpoint.appending(path: "profiles").appending(path: id))
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                request.timeoutInterval = 12
                do {
                    let (data, response) = try await URLSession.shared.data(for: request)
                    guard !Task.isCancelled, accountGeneration == generation else { return }
                    guard friends.contains(id) else { continue }
                    switch (response as? HTTPURLResponse)?.statusCode {
                    case 200:
                        friendProfiles[id] = try JSONDecoder().decode(CachedFriendProfile.self, from: data)
                        saveFriendProfiles(for: account)
                    case 403, 404:
                        friendProfiles.removeValue(forKey: id)
                        saveFriendProfiles(for: account)
                        unavailable += 1
                    case 503:
                        profileStatus = "Clerk profile service is running but needs configuration."
                        return
                    case 401, 429:
                        profileStatus = "Clerk profile refresh paused. Cached profiles are still available."
                        return
                    default:
                        unavailable += 1
                    }
                } catch {
                    guard !Task.isCancelled, accountGeneration == generation else { return }
                    unavailable += 1
                }
            }
            profileStatus = unavailable == 0 ? "Clerk profiles refreshed." : "\(unavailable) Clerk profiles unavailable."
        } catch {
            guard !Task.isCancelled, accountGeneration == generation else { return }
            profileStatus = "Could not refresh Clerk profiles."
        }
    }

    private func saveFriendProfiles(for account: String) {
        if let data = try? JSONEncoder().encode(friendProfiles) {
            UserDefaults.standard.set(data, forKey: accountKey("clerkProfiles", for: account))
        }
    }

    func proximityLabel(for friend: String) -> String {
        if pausedFriends.contains(friend) { return "Location paused" }
        guard let shared = currentFriendLocation(for: friend) else { return "Location unavailable" }
        if isSharing, let reading = readings[friend], abs(reading.updatedAt.timeIntervalSinceNow) < 120 {
            if reading.nearby == true { return "Nearby" }
            return reading.distance.formatted(.number.precision(.fractionLength(0))) + " m away"
        }
        if !isSharing, let own = locationManager.location,
           (0...25).contains(own.horizontalAccuracy), abs(own.timestamp.timeIntervalSinceNow) < 120,
           (0...25).contains(shared.accuracy) {
            let distance = own.distance(from: CLLocation(latitude: shared.latitude, longitude: shared.longitude))
            return distance.formatted(.number.precision(.fractionLength(0))) + " m from your last location"
        }
        return "Location available"
    }

    private func currentFriendLocation(for friend: String) -> SharedLocation? {
        guard !pausedFriends.contains(friend), let location = friendLocations[friend],
              abs(location.updatedAt - Date().timeIntervalSince1970) < 120 else { return nil }
        return location
    }

    func friendCoordinates(for friend: String) -> String? {
        currentFriendLocation(for: friend).map {
            String(format: "%.6f, %.6f", $0.latitude, $0.longitude)
        }
    }

    func removeFriend(_ code: String) async -> Bool {
        guard let id = connectionIDs[code], let account = myCode, !isRemovingFriend else { return false }
        connectionGeneration = UUID()
        let generation = connectionGeneration
        isRemovingFriend = true
        removalError = nil
        defer { if myCode == account { isRemovingFriend = false } }
        do {
            _ = try await sharingRequest(["connections", id.uuidString], method: "DELETE")
            guard myCode == account, connectionGeneration == generation else { return false }
            connectionIDs.removeValue(forKey: code)
            pausedFriends.remove(code)
            friendLocations.removeValue(forKey: code)
            friends.removeAll { $0 == code }
            readings.removeValue(forKey: code)
            friendProfiles.removeValue(forKey: code)
            saveFriendProfiles(for: account)
            if friends.isEmpty { stopTracking() } else { updateProximity() }
            return true
        } catch {
            guard myCode == account else { return false }
            removalError = error.localizedDescription
            return false
        }
    }

    func start() {
        guard let myCode, !friends.isEmpty, !isSharing else { return }
        isSharing = true
        UserDefaults.standard.set(true, forKey: accountKey("sharingEnabled", for: myCode))
        setLocationPaused(false)
        status = "Waiting for location permission..."
        Task {
            do {
                let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                if !granted { status = "Notifications are off. Enable them in Settings to receive alerts." }
            } catch {
                status = "Notification permission: \(error.localizedDescription)"
            }
        }
        if locationManager.authorizationStatus == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        } else {
            beginUpdatesIfAuthorized()
            requestAlwaysIfNeeded()
        }
    }

    func chooseAllowedApps() {
        Task {
            do {
                try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
                appSelectionDraft = allowedApps
                isPickerPresented = true
            } catch {
                shieldMessage = "Screen Time authorization failed: \(error.localizedDescription)"
            }
        }
    }

    func saveAllowedApps() {
        guard appSelectionDraft.categoryTokens.isEmpty, appSelectionDraft.webDomainTokens.isEmpty,
              !appSelectionDraft.applicationTokens.isEmpty, appSelectionDraft.applicationTokens.count <= 50 else {
            shieldMessage = "Choose 1–50 individual apps. Your previous selection is still saved."
            return
        }
        guard let data = try? JSONEncoder().encode(appSelectionDraft) else {
            shieldMessage = "Could not save your selection."
            return
        }
        allowedApps = appSelectionDraft
        UserDefaults.standard.set(data, forKey: "allowedApps")
        shieldMessage = "Apps saved. Shielding activates when you’re sharing and a friend is nearby."
        updateShield(nearby: wasNearby == true)
    }

    private func updateShield(nearby: Bool) {
        if isSharing && nearby && AuthorizationCenter.shared.authorizationStatus == .approved && !allowedApps.applicationTokens.isEmpty && allowedApps.applicationTokens.count <= 50 {
            shieldStore.shield.applicationCategories = .all(except: allowedApps.applicationTokens)
        } else {
            shieldStore.shield.applicationCategories = nil
        }
    }

    private func endLiveActivity() {
        Task {
            for activity in Activity<ProximityActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    private func updateLiveActivity(count: Int) async {
        guard isSharing, nearbyCount == count else { return }
        let state = ProximityActivityAttributes.ContentState(nearbyCount: count)
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(120))
        if let activity = Activity<ProximityActivityAttributes>.activities.first {
            await activity.update(content)
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            do {
                _ = try Activity.request(attributes: ProximityActivityAttributes(), content: content)
            } catch {
                // iOS requires the app to be in the foreground to start locally.
            }
        }
    }

    func stop() {
        if let myCode {
            UserDefaults.standard.set(false, forKey: accountKey("sharingEnabled", for: myCode))
        }
        stopTracking()
        status = "Location paused."
        setLocationPaused(true)
    }

    private func setLocationPaused(_ paused: Bool) {
        let generation = accountGeneration
        let previous = locationIntentTask
        locationIntentTask = Task {
            await previous?.value
            guard accountGeneration == generation else { return }
            do {
                _ = try await sharingRequest(paused ? ["location"] : ["location", "resume"],
                                             method: paused ? "DELETE" : "POST")
            } catch {
                guard accountGeneration == generation else { return }
                status = "Could not update location status: \(error.localizedDescription)"
            }
        }
    }

    private func stopTracking() {
        trackingGeneration = UUID()
        isSharing = false
        lastUploadedLocationDate = nil
        lastLocationPoll = .distantPast
        updateShield(nearby: false)
        endLiveActivity()
        timer?.invalidate()
        timer = nil
        locationManager.stopUpdatingLocation()
        locationManager.stopMonitoringSignificantLocationChanges()
        locationManager.allowsBackgroundLocationUpdates = false
        wasNearby = nil
        readings.removeAll()
        nearbyCount = 0
        lastActivityUpdate = .distantPast
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard isSharing else { return }
        beginUpdatesIfAuthorized()
        requestAlwaysIfNeeded()
    }

    private func requestAlwaysIfNeeded() {
        guard isSharing, locationManager.authorizationStatus == .authorizedWhenInUse, !requestedAlways else { return }
        requestedAlways = true
        locationManager.requestAlwaysAuthorization()
    }

    private func beginUpdatesIfAuthorized() {
        switch locationManager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            locationManager.allowsBackgroundLocationUpdates = true
            locationManager.startUpdatingLocation()
            if locationManager.authorizationStatus == .authorizedAlways && CLLocationManager.significantLocationChangeMonitoringAvailable() {
                locationManager.startMonitoringSignificantLocationChanges()
            }
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if self.readings.values.contains(where: { abs($0.updatedAt.timeIntervalSinceNow) >= 120 }) {
                        self.updateProximity()
                    }
                    if self.isSharing, Date().timeIntervalSince(self.lastRefreshRequest) >= 15,
                       self.locationManager.location.map({ Date().timeIntervalSince($0.timestamp) >= 10 }) ?? true {
                        self.lastRefreshRequest = Date()
                        self.locationManager.stopUpdatingLocation()
                        self.locationManager.startUpdatingLocation()
                    }
                    self.check()
                }
            }
            status = "Waiting for a fresh location..."
            check()
        case .denied, .restricted:
            stopTracking()
            status = "Location access is unavailable. Allow it in Settings."
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let location = locations.last {
            coordinatesDiagnostic = String(format: "This phone: %.6f, %.6f", location.coordinate.latitude, location.coordinate.longitude)
            let simulated = location.sourceInformation?.isSimulatedBySoftware == true ? "simulated" : "not marked simulated"
            locationDiagnostic = "This phone: ±\(Int(max(0, location.horizontalAccuracy))) m (\(simulated)); precise location \(manager.accuracyAuthorization == .fullAccuracy ? "on" : "off")."
            if location.horizontalAccuracy < 0 { locationDiagnostic = "This phone: location accuracy unavailable (\(simulated))." }
        }
        check()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        status = "Location error: \(error.localizedDescription)"
    }

    private func check() {
        guard isSharing, !isChecking, !isSyncingConnections, !isRemovingFriend,
              Date().timeIntervalSince(lastLocationPoll) >= 2 else { return }
        guard let location = locationManager.location, location.horizontalAccuracy >= 0,
              abs(location.timestamp.timeIntervalSinceNow) < 30 else {
            status = "Waiting for a fresh location from this phone."
            return
        }
        lastLocationPoll = Date()
        isChecking = true
        let generation = trackingGeneration
        let connections = connectionGeneration
        Task {
            defer { isChecking = false }
            do {
                await locationIntentTask?.value
                guard isSharing, trackingGeneration == generation, connectionGeneration == connections else { return }
                if lastUploadedLocationDate != location.timestamp {
                    let payload = SharedLocation(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude,
                                                 accuracy: location.horizontalAccuracy, updatedAt: location.timestamp.timeIntervalSince1970)
                    _ = try await sharingRequest(["location"], method: "PUT", body: JSONEncoder().encode(payload))
                    guard isSharing, trackingGeneration == generation, connectionGeneration == connections else { return }
                    lastUploadedLocationDate = location.timestamp
                }
                let data = try await sharingRequest(["state"], includeLocations: true)
                guard isSharing, trackingGeneration == generation, connectionGeneration == connections else { return }
                let snapshot = try JSONDecoder().decode(SharingSnapshot.self, from: data)
                applyConnections(snapshot)
                guard isSharing else { return }
                for friend in snapshot.friends {
                    recordReading(friend.location, for: friend.userID, from: location)
                }
                updateProximity()
                if locationManager.accuracyAuthorization != .fullAccuracy {
                    status = "Turn on Precise Location in Settings."
                } else if readings.isEmpty {
                    status = "Waiting for recent, accurate locations from friends."
                } else {
                    status = "\(nearbyCount) nearby"
                }
            } catch {
                guard isSharing, trackingGeneration == generation else { return }
                status = "Private sharing: \(error.localizedDescription)"
            }
        }
    }

    private func recordReading(_ record: SharedLocation?, for id: String, from location: CLLocation) {
        guard !pausedFriends.contains(id), let record, (0...25).contains(record.accuracy), location.horizontalAccuracy <= 25,
              locationManager.accuracyAuthorization == .fullAccuracy else {
            readings.removeValue(forKey: id)
            return
        }
        let friendLocation = CLLocation(latitude: record.latitude, longitude: record.longitude)
        let updatedAt = Date(timeIntervalSince1970: record.updatedAt)
        var reading = readings[id] ?? FriendReading()
        let sampleKey = "\(location.timestamp.timeIntervalSince1970)-\(updatedAt.timeIntervalSince1970)"
        guard sampleKey != reading.sampleKey else { return }
        reading.sampleKey = sampleKey
        reading.samples.append(location.distance(from: friendLocation))
        if reading.samples.count > 5 { reading.samples.removeFirst() }
        reading.distance = reading.samples.sorted()[reading.samples.count / 2]
        let nearby = reading.nearby == true ? reading.distance < 60 : reading.distance <= 50
        reading.count = reading.pending == nearby ? reading.count + 1 : 1
        reading.pending = nearby
        if reading.count >= 3 { reading.nearby = nearby }
        reading.updatedAt = min(location.timestamp, updatedAt)
        readings[id] = reading
    }

    private func updateProximity() {
        guard isSharing else { return }
        readings = readings.filter { abs($0.value.updatedAt.timeIntervalSinceNow) < 120 }
        let count = readings.values.filter { $0.nearby == true }.count
        let changed = count != nearbyCount
        nearbyCount = count
        wasNearby = count > 0
        updateShield(nearby: count > 0)
        if changed || Date().timeIntervalSince(lastActivityUpdate) >= 30 {
            lastActivityUpdate = Date()
            Task { await updateLiveActivity(count: count) }
        }
        if changed {
            let notification = UNMutableNotificationContent()
            notification.title = count == 1 ? "1 friend nearby" : "\(count) friends nearby"
            notification.sound = .default
            notification.interruptionLevel = .timeSensitive
            Task {
                try? await UNUserNotificationCenter.current().add(
                    UNNotificationRequest(identifier: UUID().uuidString, content: notification, trigger: nil)
                )
            }
        }
    }
}

struct ContentView: View {
    @Bindable var manager: ProximityManager
    @Environment(Clerk.self) private var clerk
    @Environment(\.scenePhase) private var scenePhase
    @State private var authIsPresented = false
    @State private var isShowingQR = false
    @State private var copiedInvite: URL?
    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    if let user = clerk.user {
                        let name = [user.firstName, user.lastName].compactMap { $0 }.joined(separator: " ")
                        HStack(spacing: 12) {
                            UserButton()
                            VStack(alignment: .leading) {
                                Text(name.isEmpty ? (user.username ?? "Yoopa account") : name).font(.headline)
                                if let email = user.primaryEmailAddress?.emailAddress {
                                    Text(email).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                        if !manager.friends.isEmpty {
                            Button(manager.isSharing ? "Pause location" : "Resume location") {
                                if manager.isSharing { manager.stop() } else { manager.start() }
                            }
                        }
                        Button(copiedInvite == manager.inviteURL && copiedInvite != nil ? "Invite link copied" : "Copy invite link") {
                            if let url = manager.inviteURL {
                                UIPasteboard.general.url = url
                                copiedInvite = url
                                Task {
                                    try? await Task.sleep(for: .seconds(2))
                                    if copiedInvite == url { copiedInvite = nil }
                                }
                            }
                        }
                        .disabled(manager.inviteURL == nil)
                        Button("Show invite QR code") { isShowingQR = true }
                            .disabled(manager.inviteURL == nil)
                        if manager.inviteURL == nil {
                            Text(manager.inviteMessage.isEmpty ? "Preparing your invite…" : manager.inviteMessage)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Button("Sign in") { authIsPresented = true }
                    }
                }
                if manager.myCode != nil {
                    Section("Friends") {
                        if manager.friends.isEmpty {
                            Text("No friends yet").foregroundStyle(.secondary)
                        }
                        ForEach(manager.friends, id: \.self) { friend in
                            NavigationLink {
                                FriendDetailsView(manager: manager, friend: friend)
                            } label: {
                                HStack {
                                    friendAvatar(manager.friendProfiles[friend]?.imageURL, size: 26)
                                    Text(manager.friendProfiles[friend]?.name ?? "Friend \(friend.suffix(5))")
                                    Spacer()
                                    Text(manager.proximityLabel(for: friend))
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        .onDelete { offsets in
                            let removed = offsets.map { manager.friends[$0] }
                            Task {
                                for friend in removed { _ = await manager.removeFriend(friend) }
                            }
                        }
                    }
                }
                Section("App shielding") {
                    Button("Choose apps to keep available") { manager.chooseAllowedApps() }
                    Text(manager.shieldMessage).font(.footnote)
                }
                Section("Debug") {
                    Text(manager.locationDiagnostic)
                    Text(manager.coordinatesDiagnostic).monospaced()
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            }
            .navigationTitle("Yoopa")
            .sheet(isPresented: $isShowingQR) {
                NavigationStack {
                    VStack(spacing: 16) {
                        if let url = manager.inviteURL, let qrCode = inviteQRCode(for: url) {
                            Image(uiImage: qrCode)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: 240)
                                .padding(20)
                                .background(.white)
                                .accessibilityLabel("Yoopa invite QR code")
                            Text("Scan with the iPhone Camera app.")
                        } else {
                            ProgressView("Refreshing invite…")
                        }
                    }
                    .padding()
                    .navigationTitle("Invite a friend")
                    .toolbar {
                        Button("Done") { isShowingQR = false }
                    }
                }
            }
            .sheet(isPresented: $authIsPresented) {
                AuthView()
            }
            .onOpenURL { manager.openInvite($0) }
            .alert("Accept friend invite?", isPresented: Binding(
                get: { manager.myCode != nil && manager.incomingInvite != nil },
                set: { if !$0 { manager.dismissInvite() } }
            )) {
                Button("Cancel", role: .cancel) { manager.dismissInvite() }
                Button("Accept and share") {
                    if let token = manager.incomingInvite {
                        Task { await manager.acceptInvite(token) }
                    }
                }
            } message: {
                Text("Accepting starts location sharing on this phone and lets the sender start sharing automatically when Yoopa is open.")
            }
            .onChange(of: clerk.user?.id, initial: true) { _, account in
                manager.setAccount(account)
            }
            .task(id: [manager.myCode ?? ""] + manager.friends) {
                await manager.refreshFriendProfiles(using: clerk)
            }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                manager.resumeInForeground()
                while !Task.isCancelled {
                    if clerk.user != nil {
                        await manager.refreshInvite()
                        do {
                            try await manager.syncConnections()
                        } catch {
                            if !Task.isCancelled { manager.status = error.localizedDescription }
                        }
                    }
                    try? await Task.sleep(for: .seconds(3))
                }
            }
            .prefetchClerkImages()
            .familyActivityPicker(title: "Keep communication apps available", headerText: "Select individual apps such as Messages and Phone.", footerText: "Other apps are shielded when your friend is nearby.", isPresented: $manager.isPickerPresented, selection: $manager.appSelectionDraft)
            .onChange(of: manager.isPickerPresented) { _, presented in
                if !presented { manager.saveAllowedApps() }
            }

        }
    }

    private func inviteQRCode(for url: URL) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}

private struct FriendDetailsView: View {
    let manager: ProximityManager
    let friend: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            if let profile = manager.friendProfiles[friend] {
                Section {
                    HStack(spacing: 12) {
                        friendAvatar(profile.imageURL, size: 48)
                        VStack(alignment: .leading) {
                            Text(profile.name).font(.headline)
                            if let email = profile.email {
                                Text(email).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            LabeledContent("Proximity", value: manager.proximityLabel(for: friend))
            if !manager.isSharing, let coordinates = manager.friendCoordinates(for: friend) {
                LabeledContent("Last shared location", value: coordinates)
            }
            Button("Remove friend", role: .destructive) {
                Task { _ = await manager.removeFriend(friend) }
            }
            .disabled(!manager.friends.contains(friend) || manager.isRemovingFriend)
            if let error = manager.removalError {
                Text(error).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Friend")
        .onChange(of: manager.friends.contains(friend)) { _, present in
            if !present { dismiss() }
        }
    }
}

private func friendAvatar(_ url: URL?, size: CGFloat) -> some View {
    AsyncImage(url: url) { image in
        image.resizable().scaledToFill()
    } placeholder: {
        Image(systemName: "person.crop.circle").resizable().scaledToFit()
    }
    .frame(width: size, height: size)
    .clipShape(Circle())
    .accessibilityHidden(true)
}
