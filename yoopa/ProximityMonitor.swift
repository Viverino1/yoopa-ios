import ActivityKit
import CoreLocation
import FamilyControls
import ManagedSettings
import Observation
import UserNotifications
import UIKit

@Observable
@MainActor
final class ProximityMonitor: NSObject, UNUserNotificationCenterDelegate {
    private(set) var nearbySince: [String: Date] = [:]
    private(set) var settingMessage: String?
    private(set) var alertsEnabled = false {
        didSet { if oldValue != alertsEnabled { onPermissionsChanged?() } }
    }
    private(set) var blockingAuthorized = false {
        didSet { if oldValue != blockingAuthorized { onPermissionsChanged?() } }
    }
    var onPermissionsChanged: (() -> Void)?
    var showsAppPicker = false
    var selection = FamilyActivitySelection()
    private var allowedApps = FamilyActivitySelection()
    private let allowedAppsKey = "proximityAllowedApps"
    private let shields = ManagedSettingsStore(named: .init("yoopa-proximity"))
    private var previousState: ProximityActivityAttributes.ContentState?
    private var lastActivityUpdate = Date.distantPast
    private var currentActivity: Activity<ProximityActivityAttributes>?
    private var activityTask: Task<Void, Never>?
    private var accountID: String?
    private var confirmedNearby: Set<String> = []

    var usesBackgroundLocation: Bool {
        alertsEnabled || blockingAuthorized
    }

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: allowedAppsKey),
           let settings = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) {
            allowedApps = settings
        }
        blockingAuthorized = AuthorizationCenter.shared.authorizationStatus == .approved
        shields.clearAllSettings()
        UNUserNotificationCenter.current().delegate = self
    }

    func refreshPermissions() async {
        blockingAuthorized = AuthorizationCenter.shared.authorizationStatus == .approved
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        alertsEnabled = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    }

    func enableAlerts() async {
        do {
            alertsEnabled = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            settingMessage = alertsEnabled ? nil : "Allow notifications in Settings to receive proximity alerts."
        } catch {
            settingMessage = "Could not enable proximity alerts."
        }
    }

    func enableAppBlocking() async {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            blockingAuthorized = AuthorizationCenter.shared.authorizationStatus == .approved
            settingMessage = nil
            applyShields()
        } catch {
            blockingAuthorized = AuthorizationCenter.shared.authorizationStatus == .approved
            settingMessage = "Screen Time authorization is unavailable."
        }
    }

    func chooseAllowedApps() {
        selection = allowedApps
        settingMessage = nil
        showsAppPicker = true
    }

    func saveAllowedApps() {
        guard selection.categoryTokens.isEmpty, selection.webDomainTokens.isEmpty,
              selection.applicationTokens.count <= 50 else {
            settingMessage = "Choose up to 50 individual apps. Your previous selection is still saved."
            return
        }
        guard let data = try? JSONEncoder().encode(selection) else { return }
        allowedApps = selection
        UserDefaults.standard.set(data, forKey: allowedAppsKey)
        settingMessage = nil
        applyShields()
    }

    func setAccount(_ uid: String?) {
        guard uid != accountID else { return }
        accountID = uid
        confirmedNearby = uid.map {
            Set(UserDefaults.standard.stringArray(forKey: confirmationKey(for: $0)) ?? [])
        } ?? []
        clearProximity()
    }

    private func confirmationKey(for uid: String) -> String {
        "confirmedNearby.\(uid)"
    }

    func update(friends: [Friend], own: CLLocation?, enabled: Bool, now: Date = .now) {
        guard enabled, let accountID, let own, valid(own.timestamp, at: now),
              (0...100).contains(own.horizontalAccuracy) else {
            clearProximity()
            return
        }

        var confirmed = confirmedNearby
        var sessions: [String: Date] = [:]
        var candidates: [(friend: Friend, distance: Double, since: Date?, expiresAt: Date)] = []
        for friend in friends {
            guard let fix = friend.location else { continue }
            let updatedAt = Date(timeIntervalSince1970: fix.updatedAt)
            guard valid(updatedAt, at: now), (0...100).contains(fix.accuracy),
                  let distance = fix.distance(from: own), distance.isFinite else { continue }

            // Keep the last confirmed state across missed readings without keeping shields active.
            if own.horizontalAccuracy <= 25, fix.accuracy <= 25 {
                let wasNearby = confirmed.contains(friend.id)
                let isNearby = Self.isNearby(distance: distance, previouslyNearby: wasNearby)
                if isNearby {
                    sessions[friend.id] = nearbySince[friend.id] ?? now
                    if confirmed.insert(friend.id).inserted { notify("\(friend.name) is nearby") }
                } else if confirmed.remove(friend.id) != nil {
                    notify("\(friend.name) left proximity")
                }
            }
            if distance <= 500 {
                let expiresAt = min(own.timestamp, updatedAt).addingTimeInterval(30)
                candidates.append((friend, distance, sessions[friend.id], expiresAt))
            }
        }
        if confirmed != confirmedNearby {
            confirmedNearby = confirmed
            UserDefaults.standard.set(confirmed.sorted(), forKey: confirmationKey(for: accountID))
        }
        nearbySince = sessions
        applyShields()
        let together = candidates.compactMap { candidate -> (name: String, id: String, since: Date, expiresAt: Date)? in
            guard let since = candidate.since else { return nil }
            return (Self.firstName(candidate.friend.name), candidate.friend.id, since, candidate.expiresAt)
        }.sorted { ($0.since, $0.name, $0.id) < ($1.since, $1.name, $1.id) }

        if let longest = together.first {
            let names = together.map(\.name).joined(separator: ", ")
            let state = ProximityActivityAttributes.ContentState(friendName: names, distanceMeters: 0,
                                                                 togetherSince: longest.since)
            syncLiveActivity(state, staleDate: together.map(\.expiresAt).min(), now: now)
        } else if let closest = candidates.min(by: { ($0.distance, $0.friend.id) < ($1.distance, $1.friend.id) }) {
            let state = ProximityActivityAttributes.ContentState(friendName: Self.firstName(closest.friend.name),
                                                                 distanceMeters: Int(closest.distance.rounded()),
                                                                 togetherSince: nil)
            syncLiveActivity(state, staleDate: closest.expiresAt, now: now)
        } else {
            syncLiveActivity(nil, staleDate: nil, now: now)
        }
    }

    private static func firstName(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? "Friend"
    }

    private func clearProximity() {
        nearbySince = [:]
        shields.clearAllSettings()
        syncLiveActivity(nil, staleDate: nil, now: .now)
    }

    nonisolated static func isNearby(distance: Double, previouslyNearby: Bool) -> Bool {
        distance < (previouslyNearby ? 60 : 50)
    }

    private func valid(_ date: Date, at now: Date) -> Bool {
        let age = now.timeIntervalSince(date)
        return age >= -5 && age < 30
    }

    private func applyShields() {
        if nearbySince.isEmpty || AuthorizationCenter.shared.authorizationStatus != .approved {
            shields.clearAllSettings()
        } else {
            shields.shield.applications = nil
            shields.shield.applicationCategories = .all(except: allowedApps.applicationTokens)
        }
    }

    private func notify(_ title: String) {
        guard alertsEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        Task {
            try? await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            )
        }
    }

    private func syncLiveActivity(_ state: ProximityActivityAttributes.ContentState?, staleDate: Date?, now: Date) {
        if state == previousState && now.timeIntervalSince(lastActivityUpdate) < 10 { return }
        previousState = state
        lastActivityUpdate = now
        let previousTask = activityTask
        activityTask = Task {
            await previousTask?.value
            guard previousState == state else { return }
            if let state {
                guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
                let content = ActivityContent(state: state, staleDate: staleDate)
                if let activity = currentActivity ?? Activity<ProximityActivityAttributes>.activities.first {
                    currentActivity = activity
                    await activity.update(content)
                } else if UIApplication.shared.applicationState == .active {
                    currentActivity = try? Activity.request(attributes: ProximityActivityAttributes(), content: content)
                    if currentActivity == nil { lastActivityUpdate = .distantPast }
                }
            } else {
                currentActivity = nil
                for activity in Activity<ProximityActivityAttributes>.activities {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
