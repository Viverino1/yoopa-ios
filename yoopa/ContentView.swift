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
    private(set) var showsBackgroundIndicator = UserDefaults.standard.bool(forKey: "showsBackgroundLocationIndicator")
    private(set) var hasAlwaysLocation = false
    /// Proximity needs ≤25 m fixes, so reduced accuracy breaks hangout detection.
    private(set) var hasPreciseLocation = false
    private(set) var authorizationStatus = CLAuthorizationStatus.notDetermined
    var onSample: (() -> Void)?
    /// Fires after each successful upload, so friends' locations are pulled right after ours lands.
    var onUploaded: (() -> Void)?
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
    /// The public-read check only needs to pass once per account and launch.
    private var verifiedPrivateAccount: String?
    static let uploadInterval: TimeInterval = 2

    override init() {
        super.init()
        locationManager.delegate = self
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.distanceFilter = kCLDistanceFilterNone
        hasAlwaysLocation = locationManager.authorizationStatus == .authorizedAlways
        authorizationStatus = locationManager.authorizationStatus
        hasPreciseLocation = locationManager.accuracyAuthorization == .fullAccuracy
        locationManager.pausesLocationUpdatesAutomatically = false
    }

    func setAccount(_ account: String?) {
        guard account != accountID else { return }
        setLocationUploadsEnabled(false)
        accountID = account
        verifiedPrivateAccount = nil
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
        updateBackgroundLocation()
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
            if UIApplication.shared.applicationState != .background || locationManager.allowsBackgroundLocationUpdates {
                locationManager.startUpdatingLocation()
            } else {
                locationManager.stopUpdatingLocation()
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

    func didEnterBackground() {
        updateBackgroundLocation()
        if !locationManager.allowsBackgroundLocationUpdates {
            locationManager.stopUpdatingLocation()
        }
    }

    /// Uploads and friend pulls run while the phone is locked or Yoopa is in the background.
    func configureBackgroundLocation(_ enabled: Bool) {
        guard enabled != backgroundLocationEnabled else { return }
        backgroundLocationEnabled = enabled
        resumeLocationUpdates()
    }

    func setBackgroundIndicator(_ enabled: Bool) {
        showsBackgroundIndicator = enabled
        UserDefaults.standard.set(enabled, forKey: "showsBackgroundLocationIndicator")
        resumeLocationUpdates()
    }

    private func updateBackgroundLocation() {
        // iOS requires the indicator for When In Use background access. Always can run with it off.
        let status = locationManager.authorizationStatus
        let authorized = status == .authorizedAlways || (status == .authorizedWhenInUse && showsBackgroundIndicator)
        let allowsBackground = backgroundLocationEnabled && isUploadingLocation && authorized
        locationManager.showsBackgroundLocationIndicator = allowsBackground && showsBackgroundIndicator
        locationManager.allowsBackgroundLocationUpdates = allowsBackground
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

    /// Lets iOS relaunch Yoopa in the background after it was terminated (but not force-quit).
    private func updateSignificantLocationMonitoring() {
        let enabled = isUploadingLocation && backgroundLocationEnabled && hasAlwaysLocation
            && CLLocationManager.significantLocationChangeMonitoringAvailable()
        guard enabled != monitoringSignificantChanges else { return }
        monitoringSignificantChanges = enabled
        if enabled {
            locationManager.startMonitoringSignificantLocationChanges()
        } else {
            locationManager.stopMonitoringSignificantLocationChanges()
        }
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
        authorizationStatus = manager.authorizationStatus
        hasPreciseLocation = manager.accuracyAuthorization == .fullAccuracy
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

    /// Re-uploads the latest fix when Core Location is quiet (a phone sitting still), keeping it fresh for friends.
    func uploadLatestIfDue() {
        guard let location = latestLocation ?? locationManager.location else { return }
        // Re-stamp a stationary fix so friends don't treat it as stale.
        let refreshed = abs(location.timestamp.timeIntervalSinceNow) < 30 ? location : CLLocation(
            coordinate: location.coordinate, altitude: location.altitude,
            horizontalAccuracy: location.horizontalAccuracy, verticalAccuracy: location.verticalAccuracy,
            timestamp: .now
        )
        if refreshed !== location, latestLocation != nil { latestLocation = refreshed }
        uploadLocationIfNeeded(refreshed)
    }

    var isLocationPaused: Bool { accountID != nil && !isUploadingLocation }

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
            updateBackgroundLocation()
            updateSignificantLocationMonitoring()
        }
    }

    private func uploadLocationIfNeeded(_ location: CLLocation) {
        guard isUploadingLocation, let account = accountID, locationUploadTask == nil,
              locationManager.authorizationStatus == .authorizedAlways ||
                locationManager.authorizationStatus == .authorizedWhenInUse,
              CLLocationCoordinate2DIsValid(location.coordinate), location.horizontalAccuracy.isFinite,
              location.horizontalAccuracy >= 0, abs(location.timestamp.timeIntervalSinceNow) < 30,
              Date().timeIntervalSince(lastLocationUploadAttempt) >= Self.uploadInterval else { return }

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
        locationUploadTask = BackgroundWork(name: "Upload location") { [self] in
            defer {
                if locationUploadGeneration == generation { locationUploadTask = nil }
            }
            do {
                // Check once that the record isn't world-readable before sending coordinates to it.
                if verifiedPrivateAccount != account {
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
                    verifiedPrivateAccount = account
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
                    onUploaded?()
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


/// Root view: sign-in until there's an account, then the tab shell. Owns deep links, account alerts
/// and foreground handling so they work on every screen.
struct ContentView: View {
    @Bindable var runtime: ProximityRuntime
    @State private var pendingInvite: FriendInvite?
    @State private var pendingEventInvite: EventInvite?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if let user = runtime.user {
                MainShell(runtime: runtime, user: user, pendingInvite: $pendingInvite,
                          pendingEventInvite: $pendingEventInvite)
                    .id(user.uid)
            } else {
                AuthenticationView()
            }
        }
        .preferredColorScheme(.dark)
        .onOpenURL { url in
            guard !GIDSignIn.sharedInstance.handle(url) else { return }
            if let invite = FriendInvite(url: url) {
                pendingInvite = invite
            } else if let invite = EventInvite(url: url) {
                pendingEventInvite = invite
            }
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
            get: { runtime.friends.actionError != nil },
            set: { if !$0 { runtime.friends.actionError = nil } }
        )) {
            Button("OK", role: .cancel) { runtime.friends.actionError = nil }
        } message: {
            Text(runtime.friends.actionError ?? "")
        }
        .onChange(of: scenePhase, initial: true) {
            runtime.setForeground(scenePhase == .active)
            if scenePhase == .background { runtime.locations.didEnterBackground() }
        }
    }
}
