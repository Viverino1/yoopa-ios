import ActivityKit
import CoreLocation
import FamilyControls
import DeviceActivity
import Observation
import UserNotifications
import UIKit

/// The hangout you're in right now: you plus every friend within 50 m.
struct Hangout: Equatable {
    struct Person: Equatable {
        let id: String
        let name: String
        let since: Date
    }

    /// Friends present, longest-present first.
    var people: [Person]
    /// Friends who were here earlier in this hangout and have since moved away.
    var departures: [String: (name: String, at: Date)]
    /// When the longest-present friend arrived.
    var since: Date
    var latitude: Double
    var longitude: Double

    static func == (lhs: Hangout, rhs: Hangout) -> Bool {
        lhs.people == rhs.people && lhs.since == rhs.since && lhs.latitude == rhs.latitude
            && lhs.longitude == rhs.longitude
            && lhs.departures.mapValues(\.at) == rhs.departures.mapValues(\.at)
    }
}

/// A finished hangout, kept on this phone for the profile stats.
nonisolated struct HangoutRecord: Codable, Identifiable, Equatable, Sendable {
    var id: Double { start }
    let start: Double
    let end: Double
    let names: [String]

    var duration: TimeInterval { end - start }
}

/// Decides who's within 50 m, alerts, locks every app while anyone is, and drives the Live Activity.
@Observable
@MainActor
final class ProximityMonitor: NSObject, UNUserNotificationCenterDelegate {
    /// Friend ID → when they came within 50 m.
    private(set) var nearbySince: [String: Date] = [:]
    private(set) var hangout: Hangout?
    private(set) var history: [HangoutRecord] = []
    private(set) var settingMessage: String?
    private(set) var alertsEnabled = false {
        didSet { if oldValue != alertsEnabled { onPermissionsChanged?() } }
    }
    private(set) var blockingAuthorized = false {
        didSet { if oldValue != blockingAuthorized { onPermissionsChanged?() } }
    }
    /// Apps are unlocked until the current hangout ends ("Leave early").
    private(set) var unlockedForCurrentHangout = false
    var onPermissionsChanged: (() -> Void)?

    private(set) var blockingBreak = BlockingSchedule.window
    private(set) var isBreakActive = BlockingSchedule.window?.contains(.now) ?? false
    private let activityCenter = DeviceActivityCenter()
    private var previousState: ProximityActivityAttributes.ContentState?
    private var lastActivityUpdate = Date.distantPast
    private var currentActivity: Activity<ProximityActivityAttributes>?
    private var activityTask: Task<Void, Never>?
    private var accountID: String?
    /// Last time each nearby friend was confirmed, so a missed reading doesn't end the hangout.
    private var lastSeen: [String: Date] = [:]
    private var names: [String: String] = [:]
    /// nil until the first apply, so a lock left over from a previous launch is cleared once.
    private var shieldsApplied: Bool?

    /// How long a friend can go without a fresh nearby reading before they count as gone.
    static let gracePeriod: TimeInterval = 45
    nonisolated static let enterDistance: Double = 50
    nonisolated static let exitDistance: Double = 60

    private var hangoutNeedsShield: Bool { hangout != nil && !unlockedForCurrentHangout }

    var appsLocked: Bool { blockingAuthorized && hangoutNeedsShield && !isBreakActive }

    /// True while you're inside an event that's happening now; set by the runtime.
    var atEvent = false {
        didSet { if oldValue != atEvent { applyShields() } }
    }

    /// Shields are on for a hangout or an event.
    var shieldsOn: Bool {
        blockingAuthorized && (hangout != nil || atEvent) && !unlockedForCurrentHangout && !isBreakActive
    }

    override init() {
        super.init()
        blockingAuthorized = AuthorizationCenter.shared.authorizationStatus == .approved
        UNUserNotificationCenter.current().delegate = self
    }

    func refreshPermissions() async {
        blockingAuthorized = AuthorizationCenter.shared.authorizationStatus == .approved
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        alertsEnabled = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
        applyShields()
    }

    func enableAlerts() async {
        do {
            alertsEnabled = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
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
#if !targetEnvironment(simulator)
            if let blockingBreak, !activityCenter.activities.contains(BlockingSchedule.activity) {
                do {
                    try activityCenter.startMonitoring(BlockingSchedule.activity, during: blockingBreak.schedule)
                } catch {
                    settingMessage = "Couldn’t resume your daily break. Open Daily break and save it again."
                }
            }
#endif
        } catch {
            blockingAuthorized = AuthorizationCenter.shared.authorizationStatus == .approved
#if targetEnvironment(simulator)
            settingMessage = "Screen Time app blocking only works on a real iPhone."
#else
            settingMessage = "Screen Time authorization is unavailable."
#endif
        }
    }

    func setHangoutUnlocked(_ unlocked: Bool) {
        guard let hangout, unlocked != unlockedForCurrentHangout else { return }
        guard unlocked ? appsLocked : canRelockHangout else { return }
        unlockedForCurrentHangout = unlocked
        applyShields()
        let now = Date.now
        syncLiveActivity(state(for: hangout), staleDate: now.addingTimeInterval(Self.gracePeriod), now: now)
    }

    var canRelockHangout: Bool {
        hangout != nil && blockingAuthorized && !isBreakActive && unlockedForCurrentHangout
    }

    // MARK: Account and persistence

    func setAccount(_ uid: String?) {
        guard uid != accountID else { return }
        accountID = uid
        nearbySince = [:]
        lastSeen = [:]
        hangout = nil
        unlockedForCurrentHangout = false
        history = []
        if let uid {
            // Restore an in-progress hangout so the timer survives relaunches.
            if let saved = UserDefaults.standard.dictionary(forKey: key("nearbySince", uid)) as? [String: Double] {
                nearbySince = saved.mapValues { Date(timeIntervalSince1970: $0) }
                lastSeen = nearbySince.mapValues { _ in Date.now }
            }
            names = UserDefaults.standard.dictionary(forKey: key("nearbyNames", uid)) as? [String: String] ?? [:]
            if let data = UserDefaults.standard.data(forKey: key("hangoutHistory", uid)),
               let records = try? JSONDecoder().decode([HangoutRecord].self, from: data) {
                history = records
            }
        }
        applyShields()
        if nearbySince.isEmpty {
            syncLiveActivity(nil, staleDate: nil, now: .now)
        }
    }

    private func key(_ name: String, _ uid: String) -> String { "\(name).\(uid)" }

    private func persistNearby() {
        guard let accountID else { return }
        UserDefaults.standard.set(nearbySince.mapValues(\.timeIntervalSince1970), forKey: key("nearbySince", accountID))
        UserDefaults.standard.set(names, forKey: key("nearbyNames", accountID))
    }

    private func record(_ ended: Hangout, end: Date) {
        guard let accountID, end.timeIntervalSince(ended.since) >= 60 else { return }
        let names = (ended.people.map(\.name) + ended.departures.values.map(\.name))
        history.insert(HangoutRecord(start: ended.since.timeIntervalSince1970, end: end.timeIntervalSince1970,
                                     names: Array(Set(names)).sorted()), at: 0)
        history = Array(history.prefix(200))
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: key("hangoutHistory", accountID))
        }
    }

    // MARK: Proximity

    /// Called after every upload/pull. `own` is this phone's latest fix.
    func update(friends: [Friend], own: CLLocation?, enabled: Bool, now: Date = .now) {
        guard enabled, accountID != nil else {
            endHangout(now: now, notifyLeaves: false)
            return
        }
        refreshBreakStatus(at: now)
        let ownValid = own.map { valid($0.timestamp, at: now) && (0...100).contains($0.horizontalAccuracy) } ?? false

        var next = nearbySince
        let previous = Set(nearbySince.keys)
        let friendIDs = Set(friends.map(\.id))

        if let own, ownValid {
            for friend in friends {
                guard let fix = friend.location else { continue }
                let updatedAt = Date(timeIntervalSince1970: fix.updatedAt)
                guard valid(updatedAt, at: now), (0...100).contains(fix.accuracy),
                      let distance = fix.distance(from: own), distance.isFinite else { continue }
                if Self.isNearby(distance: distance, previouslyNearby: next[friend.id] != nil) {
                    if next[friend.id] == nil { next[friend.id] = now }
                    lastSeen[friend.id] = now
                    names[friend.id] = friend.name
                } else {
                    next[friend.id] = nil
                    lastSeen[friend.id] = nil
                }
            }
        }
        // Drop removed friends and anyone without a fresh nearby reading for the grace period.
        for id in next.keys where !friendIDs.contains(id)
            || now.timeIntervalSince(lastSeen[id] ?? .distantPast) > Self.gracePeriod {
            next[id] = nil
            lastSeen[id] = nil
        }

        let arrived = Set(next.keys).subtracting(previous)
        let left = previous.subtracting(next.keys)
        nearbySince = next

        if !arrived.isEmpty {
            let arrivedNames = arrived.compactMap { names[$0] }.map(Self.firstName).sorted()
            notify(title: ListFormatter.localizedString(byJoining: arrivedNames) + (arrived.count == 1 ? " is nearby" : " are nearby"),
                   body: blockingAuthorized && !isBreakActive ? "You're together. Your apps are locked until you part ways." : "You're together!")
        }
        if !left.isEmpty, !next.isEmpty {
            let leftNames = left.compactMap { names[$0] }.map(Self.firstName).sorted()
            notify(title: ListFormatter.localizedString(byJoining: leftNames) + " left", body: nil)
        }

        if next.isEmpty {
            endHangout(now: now, notifyLeaves: !left.isEmpty)
        } else {
            let people = next.map { Hangout.Person(id: $0.key, name: names[$0.key] ?? "Friend", since: $0.value) }
                .sorted { ($0.since, $0.name) < ($1.since, $1.name) }
            var departures = hangout?.departures ?? [:]
            for id in left { departures[id] = (names[id] ?? "Friend", now) }
            for id in next.keys { departures[id] = nil }
            let coordinate = own?.coordinate ?? CLLocationCoordinate2D(latitude: hangout?.latitude ?? 0,
                                                                         longitude: hangout?.longitude ?? 0)
            let updated = Hangout(people: people, departures: departures, since: people[0].since,
                                  latitude: coordinate.latitude, longitude: coordinate.longitude)
            if updated != hangout { hangout = updated }
            let stale = now.addingTimeInterval(Self.gracePeriod)
            syncLiveActivity(state(for: updated), staleDate: stale, now: now)
        }
        if next != [:] || !previous.isEmpty { persistNearby() }
        applyShields()
    }

    private func endHangout(now: Date, notifyLeaves: Bool) {
        if let ended = hangout {
            record(ended, end: now)
            if notifyLeaves, now.timeIntervalSince(ended.since) >= 60 { notify(title: "Hangout over", body: "Together for \(Elapsed.short(since: ended.since, now: now)). Apps unlocked.") }
        }
        if !nearbySince.isEmpty { nearbySince = [:] }
        lastSeen = [:]
        if hangout != nil { hangout = nil }
        unlockedForCurrentHangout = false
        persistNearby()
        applyShields()
        syncLiveActivity(nil, staleDate: nil, now: now)
    }

    private func state(for hangout: Hangout) -> ProximityActivityAttributes.ContentState {
        ProximityActivityAttributes.ContentState(
            friendNames: hangout.people.map { Self.firstName($0.name) }.joined(separator: ", "),
            friendCount: hangout.people.count,
            togetherSince: hangout.since,
            appsLocked: shieldsOn
        )
    }

    static func firstName(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? "Friend"
    }

    nonisolated static func isNearby(distance: Double, previouslyNearby: Bool) -> Bool {
        distance < (previouslyNearby ? exitDistance : enterDistance)
    }

    private func valid(_ date: Date, at now: Date) -> Bool {
        let age = now.timeIntervalSince(date)
        return age >= -10 && age < 60
    }

    // MARK: App blocking

    enum BlockingBreakError: Error {
        case invalidTime
    }

    func saveBlockingBreak(_ window: BlockingBreak?) throws {
        if let window {
            guard window.isValid else { throw BlockingBreakError.invalidTime }
#if !targetEnvironment(simulator)
            try activityCenter.startMonitoring(BlockingSchedule.activity, during: window.schedule)
#endif
        } else {
            activityCenter.stopMonitoring([BlockingSchedule.activity])
        }
        BlockingSchedule.window = window
        blockingBreak = window
        refreshBreakStatus()
    }

    func refreshBreakStatus(at now: Date = .now) {
        let active = blockingBreak?.contains(now) ?? false
        guard isBreakActive != active else { return }
        isBreakActive = active
        applyShields()
        if let hangout {
            syncLiveActivity(state(for: hangout), staleDate: now.addingTimeInterval(Self.gracePeriod), now: now)
        }
    }

    private func applyShields() {
        let wantsLock = accountID != nil && (hangout != nil || atEvent) && !unlockedForCurrentHangout
            && AuthorizationCenter.shared.authorizationStatus == .approved
        let expiry = BlockingSchedule.lockExpiry
        let now = Date.now
        if wantsLock && expiry.timeIntervalSince(now) < 30 {
            BlockingSchedule.lockExpiry = now.addingTimeInterval(Self.gracePeriod)
        } else if !wantsLock && expiry != .distantPast {
            BlockingSchedule.lockExpiry = .distantPast
        }

        let lock = wantsLock && !isBreakActive
        guard lock != shieldsApplied else { return }
        shieldsApplied = lock
        BlockingSchedule.applyShield(lock)
    }

    // MARK: Notifications

    func notify(title: String, body: String?) {
        guard alertsEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        if let body { content.body = body }
        content.sound = .default
        content.interruptionLevel = .timeSensitive
        Task {
            try? await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            )
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    // MARK: Live Activity

    private func syncLiveActivity(_ state: ProximityActivityAttributes.ContentState?, staleDate: Date?, now: Date) {
        if state == previousState && now.timeIntervalSince(lastActivityUpdate) < 15 { return }
        previousState = state
        lastActivityUpdate = now
        let previousTask = activityTask
        activityTask = Task {
            await previousTask?.value
            guard previousState == state else { return }
            if let state {
                guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
                let content = ActivityContent(state: state, staleDate: staleDate)
                let activities = Activity<ProximityActivityAttributes>.activities
                if let activity = activities.first(where: { $0.activityState == .active || $0.activityState == .stale }) {
                    currentActivity = activity
                    await activity.update(content)
                } else {
                    // Starting one from the background can fail; retry on the next update.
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
}
