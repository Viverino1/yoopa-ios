import SwiftUI
import FirebaseAuth
import FirebaseCore
import GoogleSignIn
import CoreLocation
import FamilyControls
import Observation
import UIKit

private struct LocationUpload: Encodable {
    let latitude: Double
    let longitude: Double
    let accuracy: Double
    let updatedAt: Double
}

@Observable
@MainActor
final class LocationUploadManager: NSObject, CLLocationManagerDelegate {
    private(set) var accountID: String?
    private(set) var isUploadingLocation = false {
        didSet { onTrackingChanged?() }
    }
    private(set) var hasAlwaysLocation = false
    var onSample: (() -> Void)?
    var onTrackingChanged: (() -> Void)?
    private(set) var locationUploadStatus = ""
    private(set) var lastLocationUpload: Date?
    private(set) var latestLocation: CLLocation?
    private(set) var locationDiagnostic = "Waiting for a location."
    private(set) var coordinatesDiagnostic = "This phone: waiting for coordinates."

    private let locationManager = CLLocationManager()
    private var locationUploadTask: BackgroundWork?
    private var backgroundLocationEnabled = false
    private var monitoringSignificantChanges = false
    private var locationUploadGeneration = UUID()
    private var lastLocationUploadAttempt = Date.distantPast

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = kCLDistanceFilterNone
        hasAlwaysLocation = locationManager.authorizationStatus == .authorizedAlways
        locationManager.pausesLocationUpdatesAutomatically = false
    }

    func setAccount(_ account: String?) {
        guard account != accountID else { return }
        setLocationUploadsEnabled(false)
        accountID = account
        lastLocationUpload = nil
        latestLocation = nil
        guard let account else { return }
        if UserDefaults.standard.object(forKey: accountKey("locationUploadsEnabled", for: account)) as? Bool != false {
            setLocationUploadsEnabled(true)
        }
    }

    private func accountKey(_ key: String, for account: String) -> String {
        "\(key).\(account)"
    }

    func resumeLocationUpdates() {
        guard isUploadingLocation else { return }
        switch locationManager.authorizationStatus {
        case .notDetermined:
            if UIApplication.shared.applicationState != .background {
                locationManager.requestWhenInUseAuthorization()
            }
        case .authorizedAlways:
            if UIApplication.shared.applicationState != .background || backgroundLocationEnabled {
                locationManager.startUpdatingLocation()
            }
        case .authorizedWhenInUse:
            if UIApplication.shared.applicationState != .background {
                locationManager.startUpdatingLocation()
            }
        case .denied, .restricted:
            locationManager.stopUpdatingLocation()
            latestLocation = nil
            onTrackingChanged?()
            locationUploadStatus = "Allow location access in Settings to upload."
        @unknown default:
            break
        }
        updateSignificantLocationMonitoring()
    }

    func configureBackgroundLocation(_ enabled: Bool) {
#if !targetEnvironment(simulator)
        guard enabled != backgroundLocationEnabled else { return }
        backgroundLocationEnabled = enabled
        locationManager.allowsBackgroundLocationUpdates = enabled
        locationManager.showsBackgroundLocationIndicator = enabled
        resumeLocationUpdates()
#endif
    }

    func requestAlwaysLocation() {
        guard UIApplication.shared.applicationState == .active else { return }
        switch locationManager.authorizationStatus {
        case .notDetermined, .authorizedWhenInUse:
            locationManager.requestAlwaysAuthorization()
        case .denied, .restricted:
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        default:
            break
        }
    }

    private func updateSignificantLocationMonitoring() {
#if !targetEnvironment(simulator)
        let enabled = isUploadingLocation && backgroundLocationEnabled && hasAlwaysLocation
            && CLLocationManager.significantLocationChangeMonitoringAvailable()
        guard enabled != monitoringSignificantChanges else { return }
        monitoringSignificantChanges = enabled
        if enabled {
            locationManager.startMonitoringSignificantLocationChanges()
        } else {
            locationManager.stopMonitoringSignificantLocationChanges()
        }
#endif
    }

#if targetEnvironment(simulator)
    func refreshSimulatedLocation() {
        guard isUploadingLocation,
              locationManager.authorizationStatus == .authorizedAlways ||
                locationManager.authorizationStatus == .authorizedWhenInUse else { return }
        if let location = latestLocation, abs(location.timestamp.timeIntervalSinceNow) < 6 {
            uploadLocationIfNeeded(location)
        } else {
            // A stationary simulated location may stop producing delegate callbacks.
            locationManager.stopUpdatingLocation()
            locationManager.startUpdatingLocation()
        }
    }
#endif

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        hasAlwaysLocation = manager.authorizationStatus == .authorizedAlways
        resumeLocationUpdates()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        if CLLocationCoordinate2DIsValid(location.coordinate),
           location.horizontalAccuracy.isFinite, location.horizontalAccuracy >= 0,
           latestLocation.map({ $0.timestamp <= location.timestamp }) ?? true {
            latestLocation = location
            onSample?()
        }
        uploadLocationIfNeeded(location)
        coordinatesDiagnostic = String(format: "This phone: %.6f, %.6f", location.coordinate.latitude, location.coordinate.longitude)
        if location.horizontalAccuracy.isFinite && location.horizontalAccuracy >= 0 {
            locationDiagnostic = "This phone: ±\(Int(location.horizontalAccuracy)) m"
        } else {
            locationDiagnostic = "This phone: location accuracy unavailable."
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        locationDiagnostic = "Location error: \(error.localizedDescription)"
    }

    func updateLocationUploadPreference(_ enabled: Bool) {
        guard let account = accountID else { return }
        UserDefaults.standard.set(enabled, forKey: accountKey("locationUploadsEnabled", for: account))
        setLocationUploadsEnabled(enabled)
    }

    private func setLocationUploadsEnabled(_ enabled: Bool) {
        guard enabled != isUploadingLocation else { return }
        if enabled {
            guard accountID != nil else { return }
            isUploadingLocation = true
            locationUploadStatus = "Waiting for a fresh location."
            resumeLocationUpdates()
            if let location = locationManager.location {
                uploadLocationIfNeeded(location)
            }
        } else {
            isUploadingLocation = false
            locationUploadGeneration = UUID()
            locationUploadTask?.cancel()
            locationUploadTask = nil
            lastLocationUploadAttempt = .distantPast
            locationUploadStatus = ""
            locationManager.stopUpdatingLocation()
            updateSignificantLocationMonitoring()
        }
    }

    private func uploadLocationIfNeeded(_ location: CLLocation) {
        guard isUploadingLocation, let account = accountID, locationUploadTask == nil,
              locationManager.authorizationStatus == .authorizedAlways ||
                locationManager.authorizationStatus == .authorizedWhenInUse,
              CLLocationCoordinate2DIsValid(location.coordinate), location.horizontalAccuracy.isFinite,
              location.horizontalAccuracy >= 0, abs(location.timestamp.timeIntervalSinceNow) < 30,
              Date().timeIntervalSince(lastLocationUploadAttempt) >= 5 else { return }

        guard let databaseURL = FirebaseApp.app()?.options.databaseURL,
              let endpoint = URL(string: databaseURL), endpoint.scheme == "https", endpoint.host != nil,
              var components = URLComponents(
                url: endpoint.appending(path: "locations").appending(path: "\(account).json"),
                resolvingAgainstBaseURL: false
              ) else {
            locationUploadStatus = "Firebase Realtime Database URL is missing or invalid."
            return
        }

        lastLocationUploadAttempt = .now
        let generation = locationUploadGeneration
        let payload = LocationUpload(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            accuracy: location.horizontalAccuracy,
            updatedAt: location.timestamp.timeIntervalSince1970
        )
        locationUploadTask = BackgroundWork(name: "Upload location") {
            defer {
                if locationUploadGeneration == generation { locationUploadTask = nil }
            }
            do {
                // Check the exact record before sending coordinates to a database in test mode.
                components.queryItems = [URLQueryItem(name: "shallow", value: "true")]
                guard let accessCheckURL = components.url else { return }
                let accessCheck = URLRequest(url: accessCheckURL, cachePolicy: .reloadIgnoringLocalCacheData,
                                             timeoutInterval: 10)
                let (_, accessResponse) = try await URLSession.shared.data(for: accessCheck)
                guard !Task.isCancelled, locationUploadGeneration == generation else { return }
                let accessStatus = (accessResponse as? HTTPURLResponse)?.statusCode
                guard accessStatus == 401 || accessStatus == 403 else {
                    locationUploadStatus = "Could not verify private Firebase access. Check the location rules."
                    return
                }

                guard let user = Auth.auth().currentUser, user.uid == account else { return }
                let token = try await user.getIDToken()
                guard !Task.isCancelled, locationUploadGeneration == generation,
                      Auth.auth().currentUser?.uid == account else { return }
                components.queryItems = [
                    URLQueryItem(name: "auth", value: token),
                    URLQueryItem(name: "print", value: "silent")
                ]
                guard let url = components.url else {
                    locationUploadStatus = "Could not form the Firebase Database request."
                    return
                }
                var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
                request.httpMethod = "PUT"
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try JSONEncoder().encode(payload)
                let (_, response) = try await URLSession.shared.data(for: request)
                guard !Task.isCancelled, locationUploadGeneration == generation else { return }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                switch status {
                case 200..<300:
                    lastLocationUpload = .now
                    locationUploadStatus = ""
                case 401, 403:
                    locationUploadStatus = "Firebase denied the write. Check the location rules."
                default:
                    locationUploadStatus = "Firebase location upload failed (HTTP \(status))."
                }
            } catch {
                guard !Task.isCancelled, locationUploadGeneration == generation else { return }
                locationUploadStatus = "Location upload failed. Waiting to retry."
            }
        }
    }

}

struct ContentView: View {
    @Bindable var runtime: ProximityRuntime
    private var manager: LocationUploadManager { runtime.locations }
    private var user: FirebaseAuth.User? { runtime.user }
    private var friends: FriendsManager { runtime.friends }
    private var proximity: ProximityMonitor { runtime.proximity }
    @State private var pendingInvite: FriendInvite?
    @State private var qrInvite: FriendInvite?
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        @Bindable var proximity = proximity
        NavigationStack {
            Form {
                Section("Account") {
                    if let user {
                        HStack(spacing: 12) {
                            ProfilePhoto(url: user.photoURL, size: 48)
                            VStack(alignment: .leading) {
                                Text(user.displayName ?? "Yoopa account").font(.headline)
                                if let email = user.email {
                                    Text(email).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    } else {
                        AuthenticationView()
                    }
                }
                if user != nil {
                    Section {
                        Button("Sign out", role: .destructive) {
                            do {
                                try Auth.auth().signOut()
                                GIDSignIn.sharedInstance.signOut()
                            } catch {
                                runtime.accountError = error.localizedDescription
                            }
                        }
                    }
                }
                if manager.accountID != nil {
                    Section {
                        Button(manager.isUploadingLocation ? "Pause location updates" : "Resume location updates") {
                            manager.updateLocationUploadPreference(!manager.isUploadingLocation)
                        }
                        if let lastUpload = manager.lastLocationUpload {
                            TimelineView(.periodic(from: lastUpload, by: 1)) { context in
                                let seconds = max(0, Int(context.date.timeIntervalSince(lastUpload)))
                                Text("Last uploaded \(seconds)s ago")
                                    .monospacedDigit()
                            }
                            .font(.footnote)
                        }
                        if !manager.locationUploadStatus.isEmpty {
                            Text(manager.locationUploadStatus).font(.footnote)
                        }
                    } header: {
                        Text("Firebase location")
                    } footer: {
                        Text("Your friends can see your most recent location, even when uploads are off.")
                    }
                }
                if let user, manager.accountID == user.uid {
                    Section {
                        if proximity.blockingAuthorized {
                            Button("Choose apps to allow") { proximity.chooseAllowedApps() }
                        } else {
                            Button("Enable app blocking") { Task { await proximity.enableAppBlocking() } }
                        }
                        if !proximity.alertsEnabled {
                            Button("Enable proximity alerts") { Task { await proximity.enableAlerts() } }
                        }
                        if proximity.usesBackgroundLocation && !manager.hasAlwaysLocation {
                            Button("Allow background location") { manager.requestAlwaysLocation() }
                        }
                        if let message = proximity.settingMessage {
                            Text(message).font(.footnote).foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("Proximity")
                    } footer: {
                        Text("When a friend is nearby, Yoopa blocks eligible apps except those you allow. Always Location and Precise Location help proximity alerts work while your phone is locked.")
                    }
                    FriendsSections(manager: friends, locationManager: manager, proximity: proximity, uid: user.uid,
                                    pendingInvite: $pendingInvite, qrInvite: $qrInvite)
                        .id(user.uid)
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
            .sheet(item: $qrInvite) { invite in
                InviteQRCodeView(invite: invite)
            }
            .onOpenURL { url in
                if !GIDSignIn.sharedInstance.handle(url), let invite = FriendInvite(url: url) {
                    pendingInvite = invite
                }
            }
            .onChange(of: user?.uid) {
                qrInvite = nil
            }
            .alert("Could not sign out", isPresented: Binding(
                get: { runtime.accountError != nil },
                set: { if !$0 { runtime.accountError = nil } }
            )) {
                Button("OK", role: .cancel) { runtime.accountError = nil }
            } message: {
                Text(runtime.accountError ?? "")
            }
            .alert("Friend sharing", isPresented: Binding(
                get: { friends.actionError != nil },
                set: { if !$0 { friends.actionError = nil } }
            )) {
                Button("OK", role: .cancel) { friends.actionError = nil }
            } message: {
                Text(friends.actionError ?? "")
            }
            .familyActivityPicker(title: "Choose apps to allow", headerText: "Select individual apps to keep available when a friend is nearby.", isPresented: $proximity.showsAppPicker, selection: $proximity.selection)
            .onChange(of: proximity.showsAppPicker) { _, showing in
                if !showing { proximity.saveAllowedApps() }
            }
            .refreshable { await runtime.pullToRefresh() }
            .onChange(of: scenePhase, initial: true) {
                runtime.setForeground(scenePhase == .active)
            }
        }
    }
}
