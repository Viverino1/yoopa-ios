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
    /// Group hangouts you're part of right now. Apps lock only during these.
    private(set) var hangouts: [GroupHangout] = []
    private var hangoutGroups: [YoopaGroup] = []
    /// This phone's apps for each agreed group app, keyed "groupID/appID". App tokens can't be shared
    /// between people, so each member links the group's agreed names to their own apps.
    private var linkedApps: [String: FamilyActivitySelection] = [:]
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

    // MARK: Group allowed apps on this phone

    func linkedSelection(groupID: String, appID: String) -> FamilyActivitySelection? {
        linkedApps["\(groupID)/\(appID)"]
    }

    /// Saves which of this phone's apps match an agreed group app. Returns false if the selection is invalid.
    @discardableResult
    func linkApp(groupID: String, appID: String, selection: FamilyActivitySelection) -> Bool {
        guard selection.categoryTokens.isEmpty, selection.webDomainTokens.isEmpty,
              (1...5).contains(selection.applicationTokens.count) else {
            settingMessage = "Choose 1 to 5 individual apps for this name."
            return false
        }
        linkedApps["\(groupID)/\(appID)"] = selection
        saveLinkedApps()
        settingMessage = nil
        applyShields()
        return true
    }

    func unlinkApp(groupID: String, appID: String) {
        linkedApps["\(groupID)/\(appID)"] = nil
        saveLinkedApps()
        applyShields()
    }

    private func linkedAppsKey(for uid: String) -> String { "groupLinkedApps.\(uid)" }

    private func saveLinkedApps() {
        guard let accountID, let data = try? JSONEncoder().encode(linkedApps) else { return }
        UserDefaults.standard.set(data, forKey: linkedAppsKey(for: accountID))
    }

    func setAccount(_ uid: String?) {
        guard uid != accountID else { return }
        accountID = uid
        confirmedNearby = uid.map {
            Set(UserDefaults.standard.stringArray(forKey: confirmationKey(for: $0)) ?? [])
        } ?? []
        linkedApps = uid.flatMap { UserDefaults.standard.data(forKey: linkedAppsKey(for: $0)) }
            .flatMap { try? JSONDecoder().decode([String: FamilyActivitySelection].self, from: $0) } ?? [:]
        clearProximity()
    }

    private func confirmationKey(for uid: String) -> String {
        "confirmedNearby.\(uid)"
    }

    func update(friends: [Friend], own: CLLocation?, enabled: Bool, groups: [YoopaGroup], now: Date = .now) {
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
        updateHangouts(groups: groups, own: own, accountID: accountID, now: now)
        applyShields(now: now)

        if let hangout = hangouts.min(by: { ($0.since, $0.id) < ($1.since, $1.id) }) {
            let names = hangout.memberIDs.filter { $0 != accountID }
                .map { Self.firstName(hangout.memberNames[$0] ?? "Friend") }
                .joined(separator: ", ")
            let state = ProximityActivityAttributes.ContentState(friendName: "\(hangout.name) · \(names)",
                                                                 distanceMeters: 0, togetherSince: hangout.since)
            let present = Set(hangout.memberIDs)
            let staleDate = candidates.filter { present.contains($0.friend.id) }.map(\.expiresAt).min()
            syncLiveActivity(state, staleDate: staleDate, now: now)
            return
        }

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

    /// A group hangout is you plus any joined members of the same group who are confirmed nearby.
    private func updateHangouts(groups: [YoopaGroup], own: CLLocation, accountID: String, now: Date) {
        var next: [GroupHangout] = []
        var active: [YoopaGroup] = []
        for group in groups where group.isJoined(accountID) {
            let present = group.joinedIDs.filter { $0 != accountID && nearbySince[$0] != nil }
            guard !present.isEmpty else { continue }
            let previous = hangouts.first { $0.groupID == group.id }
            var departures = previous?.departures ?? [:]
            for memberID in previous?.memberIDs ?? [] where memberID != accountID && !present.contains(memberID) {
                if departures[memberID] == nil { departures[memberID] = now }
            }
            for memberID in present { departures[memberID] = nil }
            let ids = [accountID] + present
            next.append(GroupHangout(
                id: group.id, groupID: group.id, name: group.name, memberIDs: ids,
                memberNames: Dictionary(uniqueKeysWithValues: (ids + departures.keys).map { ($0, group.name(of: $0)) }),
                since: previous?.since ?? now, includesMe: true, departures: departures,
                latitude: own.coordinate.latitude, longitude: own.coordinate.longitude
            ))
            active.append(group)
        }
        hangoutGroups = active
        if next != hangouts { hangouts = next }
    }

    /// Whether your apps are locked for this hangout right now (for status text).
    func isLocking(groupID: String, now: Date = .now) -> Bool {
        blockingAuthorized && restrictingGroups(now: now).contains { $0.id == groupID }
    }

    private func restrictingGroups(now: Date) -> [YoopaGroup] {
        hangoutGroups.filter { !$0.isInNoLockWindow(at: now) }
    }

    private func allowedTokens(for group: YoopaGroup) -> Set<ApplicationToken> {
        group.agreedApps.reduce(into: Set<ApplicationToken>()) { tokens, app in
            tokens.formUnion(linkedApps["\(group.id)/\(app.id)"]?.applicationTokens ?? [])
        }
    }

    private func clearProximity() {
        nearbySince = [:]
        hangouts = []
        hangoutGroups = []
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

    /// Locks only while you're in a group hangout. Groups inside a no-lock window add no restriction,
    /// so the lock lifts only when every active group is in one. With several restricting groups,
    /// only apps every one of them allows stay open.
    private func applyShields(now: Date = .now) {
        let restricting = restrictingGroups(now: now)
        guard !restricting.isEmpty, AuthorizationCenter.shared.authorizationStatus == .approved else {
            shields.clearAllSettings()
            return
        }
        let allowed = restricting.dropFirst().reduce(allowedTokens(for: restricting[0])) {
            $0.intersection(allowedTokens(for: $1))
        }
        shields.shield.applications = nil
        shields.shield.applicationCategories = .all(except: allowed)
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
