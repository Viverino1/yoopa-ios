import CoreLocation
import FirebaseAuth
import Foundation
import Observation

// MARK: - Models
//
// Realtime Database layout (see FirebaseRules/groups.rules.json):
//   groups/{groupID} = { name, owner, createdAt, maxMembers,
//                        members/{uid} = { name, joined },
//                        noLock/{windowID} = { label, days, start, end },
//                        apps/{appID} = { name, approvals/{uid} = true } }
//   userGroups/{uid}/{groupID} = true   (index of groups a person belongs to or is invited to)

nonisolated struct GroupMember: Codable, Equatable, Sendable {
    var name: String
    var joined: Bool
}

/// A weekly window when the group's app lock is off (e.g. "Class · Mon–Fri 9–3").
nonisolated struct NoLockWindow: Codable, Equatable, Hashable, Sendable, Identifiable {
    var id = ""
    var label: String
    /// Bit 0 is Sunday through bit 6 Saturday, matching `Calendar` weekday − 1.
    var days: Int
    /// Minutes after local midnight. `end < start` spans midnight; `start == end` never matches.
    var start: Int
    var end: Int

    private enum CodingKeys: String, CodingKey { case label, days, start, end }

    func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = parts.weekday, let hour = parts.hour, let minute = parts.minute,
              start != end else { return false }
        let now = hour * 60 + minute
        let today = weekday - 1
        if start < end {
            return days & (1 << today) != 0 && now >= start && now < end
        }
        // Overnight windows: the part after midnight belongs to the previous day's entry.
        let yesterday = (today + 6) % 7
        return (days & (1 << today) != 0 && now >= start) || (days & (1 << yesterday) != 0 && now < end)
    }
}

/// An app the group may keep open. Only enforced once every joined member has approved it.
nonisolated struct GroupApp: Codable, Equatable, Hashable, Sendable, Identifiable {
    var id = ""
    var name: String
    var approvals: [String: Bool]?

    private enum CodingKeys: String, CodingKey { case name, approvals }

    func isApproved(by uid: String) -> Bool { approvals?[uid] == true }
}

nonisolated struct YoopaGroup: Codable, Equatable, Sendable, Identifiable {
    var id = ""
    var name: String
    var owner: String
    var createdAt: Double?
    var maxMembers: Int?
    var members: [String: GroupMember]?
    var noLock: [String: NoLockWindow]?
    var apps: [String: GroupApp]?

    private enum CodingKeys: String, CodingKey { case name, owner, createdAt, maxMembers, members, noLock, apps }

    static let defaultMaxMembers = 6
    static let maxNameLength = 40

    var memberIDs: [String] {
        (members ?? [:]).sorted { ($0.value.name, $0.key) < ($1.value.name, $1.key) }.map(\.key)
    }

    var joinedIDs: [String] {
        memberIDs.filter { members?[$0]?.joined == true }
    }

    var invitedIDs: [String] {
        memberIDs.filter { members?[$0]?.joined == false }
    }

    var capacity: Int { maxMembers ?? Self.defaultMaxMembers }

    func name(of uid: String) -> String { members?[uid]?.name ?? "Friend" }

    func isJoined(_ uid: String?) -> Bool {
        guard let uid else { return false }
        return members?[uid]?.joined == true
    }

    func isInvited(_ uid: String?) -> Bool {
        guard let uid else { return false }
        return members?[uid]?.joined == false
    }

    var windows: [NoLockWindow] {
        (noLock ?? [:]).map { key, value in
            var window = value
            window.id = key
            return window
        }
        .sorted { ($0.start, $0.label, $0.id) < ($1.start, $1.label, $1.id) }
    }

    var appList: [GroupApp] {
        (apps ?? [:]).map { key, value in
            var app = value
            app.id = key
            return app
        }
        .sorted { ($0.name.localizedLowercase, $0.id) < ($1.name.localizedLowercase, $1.id) }
    }

    /// Every joined member must approve an app before it stays open for anyone.
    func isAgreed(_ app: GroupApp) -> Bool {
        let joined = joinedIDs
        return !joined.isEmpty && joined.allSatisfy(app.isApproved(by:))
    }

    var agreedApps: [GroupApp] { appList.filter(isAgreed) }

    func isInNoLockWindow(at date: Date = .now) -> Bool {
        windows.contains { $0.contains(date) }
    }

    var isDuo: Bool { (members?.count ?? 0) == 2 }
}

/// Members of one group who are together right now.
struct GroupHangout: Identifiable, Equatable {
    let id: String
    let groupID: String
    let name: String
    /// People present, sorted by name. Includes the signed-in user when `includesMe`.
    var memberIDs: [String]
    var memberNames: [String: String]
    var since: Date
    var includesMe: Bool
    /// Members who were present earlier in this hangout and have since moved away.
    var departures: [String: Date] = [:]
    var latitude: Double
    var longitude: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

// MARK: - Manager

@Observable
@MainActor
final class GroupsManager {
    private(set) var groups: [YoopaGroup] = [] {
        didSet { if oldValue != groups { onGroupsChanged?() } }
    }
    /// Hangouts among your friends that you're not part of, worked out from their shared locations.
    private(set) var observedHangouts: [GroupHangout] = []
    private(set) var loadError: String?
    var actionError: String?
    var onGroupsChanged: (() -> Void)?

    private var accountID: String?
    private var generation = UUID()
    private var observedSince: [String: Date] = [:]

    // Same thresholds ProximityMonitor uses for you and a friend.
    private static let togetherMeters = 50.0
    private static let freshSeconds = 30.0
    private static let accuracyMeters = 25.0

    func setAccount(_ uid: String?) {
        guard uid != accountID else { return }
        accountID = uid
        generation = UUID()
        loadError = nil
        actionError = nil
        observedHangouts = []
        observedSince = [:]
        // Cached groups let a background launch keep locking before the first refresh finishes.
        groups = uid.map(Self.cachedGroups(for:)) ?? []
    }

    func groups(joinedBy uid: String?) -> [YoopaGroup] {
        groups.filter { $0.isJoined(uid) }
    }

    func refresh(uid: String) async {
        let generation = generation
        do {
            let database = try await FriendsDatabase.connect(as: uid)
            let index = try await database.read([String: Bool].self, at: "userGroups/\(uid)") ?? [:]
            let previous = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0) })
            let loaded = await withTaskGroup(of: (String, YoopaGroup?, Bool).self) { group in
                for groupID in index.keys {
                    group.addTask {
                        do {
                            return (groupID, try await database.read(YoopaGroup.self, at: "groups/\(groupID)"), true)
                        } catch FriendsError.rejected {
                            // No longer a member: the rules hide the group.
                            return (groupID, nil, true)
                        } catch {
                            return (groupID, nil, false)
                        }
                    }
                }
                var result: [YoopaGroup] = []
                for await (groupID, value, reachable) in group {
                    if var value {
                        value.id = groupID
                        result.append(value)
                    } else if !reachable, let cached = previous[groupID] {
                        // Keep the last copy through network errors so locking doesn't drop.
                        result.append(cached)
                    }
                }
                return result
            }
            guard !Task.isCancelled, self.generation == generation, accountID == uid else { return }
            groups = loaded
                .filter { $0.members?[uid] != nil }
                .sorted { ($0.name.localizedLowercase, $0.id) < ($1.name.localizedLowercase, $1.id) }
            loadError = nil
            Self.cache(groups, for: uid)
        } catch {
            guard !Task.isCancelled, self.generation == generation, accountID == uid else { return }
            loadError = "Could not refresh groups."
        }
    }

    // MARK: Group changes

    func create(name: String, friends: [Friend], maxMembers: Int, appNames: [String],
                windows: [NoLockWindow], uid: String) async throws {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(YoopaGroup.maxNameLength))
        guard !trimmed.isEmpty, !friends.isEmpty else { throw FriendsError.rejected }
        let database = try await FriendsDatabase.connect(as: uid)
        let groupID = Self.newKey()

        var members: [String: Any] = [uid: ["name": database.name, "joined": true]]
        for friend in friends { members[friend.id] = ["name": friend.name, "joined": false] }
        var apps: [String: Any] = [:]
        for appName in Self.uniqueAppNames(appNames) {
            apps[Self.newKey()] = ["name": appName, "approvals": [uid: true]]
        }
        var noLock: [String: Any] = [:]
        for window in windows { noLock[Self.newKey()] = Self.payload(for: window) }

        var update: [String: Any] = [
            "groups/\(groupID)": [
                "name": trimmed, "owner": uid, "createdAt": [".sv": "timestamp"],
                "maxMembers": max(maxMembers, friends.count + 1),
                "members": members, "apps": apps, "noLock": noLock
            ],
            "userGroups/\(uid)/\(groupID)": true
        ]
        for friend in friends { update["userGroups/\(friend.id)/\(groupID)"] = true }
        // A multi-path PATCH writes the group and every member's index atomically.
        _ = try await database.request("", method: "PATCH", body: update)
        await refresh(uid: uid)
    }

    func join(_ group: YoopaGroup, uid: String) async throws {
        let database = try await FriendsDatabase.connect(as: uid)
        _ = try await database.request("groups/\(group.id)/members/\(uid)/joined", method: "PUT", body: true)
        await refresh(uid: uid)
    }

    /// Declining an invite and leaving a group are the same write.
    func leave(_ group: YoopaGroup, uid: String) async throws {
        let database = try await FriendsDatabase.connect(as: uid)
        _ = try await database.request("", method: "PATCH", body: [
            "groups/\(group.id)/members/\(uid)": NSNull(),
            "userGroups/\(uid)/\(group.id)": NSNull()
        ])
        await refresh(uid: uid)
    }

    func invite(_ friends: [Friend], to group: YoopaGroup, uid: String) async throws {
        let newcomers = friends.filter { group.members?[$0.id] == nil }
        guard !newcomers.isEmpty else { return }
        guard (group.members?.count ?? 0) + newcomers.count <= group.capacity else { throw FriendsError.rejected }
        let database = try await FriendsDatabase.connect(as: uid)
        var update: [String: Any] = [:]
        for friend in newcomers {
            update["groups/\(group.id)/members/\(friend.id)"] = ["name": friend.name, "joined": false]
            update["userGroups/\(friend.id)/\(group.id)"] = true
        }
        _ = try await database.request("", method: "PATCH", body: update)
        await refresh(uid: uid)
    }

    /// Proposing an app counts as the proposer's approval.
    func proposeApp(named name: String, in group: YoopaGroup, uid: String) async throws {
        guard let appName = Self.uniqueAppNames([name]).first,
              !group.appList.contains(where: { $0.name.caseInsensitiveCompare(appName) == .orderedSame }) else { return }
        let database = try await FriendsDatabase.connect(as: uid)
        _ = try await database.request("groups/\(group.id)/apps/\(Self.newKey())", method: "PUT",
                                       body: ["name": appName, "approvals": [uid: true]])
        await refresh(uid: uid)
    }

    func approve(_ app: GroupApp, in group: YoopaGroup, uid: String) async throws {
        let database = try await FriendsDatabase.connect(as: uid)
        _ = try await database.request("groups/\(group.id)/apps/\(app.id)/approvals/\(uid)", method: "PUT", body: true)
        await refresh(uid: uid)
    }

    /// Any joined member can veto an app, which removes it for everyone.
    func remove(_ app: GroupApp, from group: YoopaGroup, uid: String) async throws {
        let database = try await FriendsDatabase.connect(as: uid)
        _ = try await database.request("groups/\(group.id)/apps/\(app.id)", method: "DELETE")
        await refresh(uid: uid)
    }

    func add(_ window: NoLockWindow, to group: YoopaGroup, uid: String) async throws {
        let database = try await FriendsDatabase.connect(as: uid)
        _ = try await database.request("groups/\(group.id)/noLock/\(Self.newKey())", method: "PUT",
                                       body: Self.payload(for: window))
        await refresh(uid: uid)
    }

    func remove(_ window: NoLockWindow, from group: YoopaGroup, uid: String) async throws {
        let database = try await FriendsDatabase.connect(as: uid)
        _ = try await database.request("groups/\(group.id)/noLock/\(window.id)", method: "DELETE")
        await refresh(uid: uid)
    }

    // MARK: Hangouts you're not in

    /// Groups friends with fresh, accurate locations into hangouts of 2+ members within 50 m.
    /// People already with you are left out, since ProximityMonitor reports that hangout.
    func updateObservedHangouts(friends: [Friend], mine: [GroupHangout], uid: String?, now: Date = .now) {
        guard let uid else {
            observedHangouts = []
            observedSince = [:]
            return
        }
        let byID = Dictionary(uniqueKeysWithValues: friends.map { ($0.id, $0) })
        var found: [GroupHangout] = []
        for group in groups where group.isJoined(uid) {
            let withMe = Set(mine.first { $0.groupID == group.id }?.memberIDs ?? [])
            let located: [(id: String, location: CLLocation)] = group.joinedIDs.compactMap { memberID in
                guard memberID != uid, !withMe.contains(memberID), let fix = byID[memberID]?.location,
                      fix.accuracy >= 0, fix.accuracy <= Self.accuracyMeters,
                      abs(now.timeIntervalSince1970 - fix.updatedAt) < Self.freshSeconds else { return nil }
                return (memberID, CLLocation(latitude: fix.latitude, longitude: fix.longitude))
            }
            for cluster in Self.clusters(located) where cluster.count >= 2 {
                let ids = cluster.map(\.id).sorted { (group.name(of: $0), $0) < (group.name(of: $1), $1) }
                let key = "\(group.id):\(ids.min() ?? "")"
                let latitude = cluster.map(\.location.coordinate.latitude).reduce(0, +) / Double(cluster.count)
                let longitude = cluster.map(\.location.coordinate.longitude).reduce(0, +) / Double(cluster.count)
                found.append(GroupHangout(
                    id: key, groupID: group.id, name: group.name, memberIDs: ids,
                    memberNames: Dictionary(uniqueKeysWithValues: ids.map { ($0, group.name(of: $0)) }),
                    // We only know when this phone first saw them together.
                    since: observedSince[key] ?? now, includesMe: false,
                    latitude: latitude, longitude: longitude
                ))
            }
        }
        observedSince = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0.since) })
        if found != observedHangouts { observedHangouts = found }
    }

    /// Single-link clustering: anyone within 50 m of someone in the cluster joins it.
    private static func clusters(_ people: [(id: String, location: CLLocation)]) -> [[(id: String, location: CLLocation)]] {
        var remaining = people
        var result: [[(id: String, location: CLLocation)]] = []
        while let seed = remaining.popLast() {
            var cluster = [seed]
            var index = 0
            while index < cluster.count {
                let current = cluster[index].location
                let (near, far) = remaining.reduce(into: ([(id: String, location: CLLocation)](), [(id: String, location: CLLocation)]())) { split, person in
                    if person.location.distance(from: current) < togetherMeters { split.0.append(person) } else { split.1.append(person) }
                }
                cluster += near
                remaining = far
                index += 1
            }
            result.append(cluster)
        }
        return result
    }

    // MARK: Helpers

    private static func newKey() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    private static func uniqueAppNames(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.compactMap { raw in
            let name = String(raw.trimmingCharacters(in: .whitespacesAndNewlines).prefix(YoopaGroup.maxNameLength))
            guard !name.isEmpty, seen.insert(name.lowercased()).inserted else { return nil }
            return name
        }
    }

    private static func payload(for window: NoLockWindow) -> [String: Any] {
        ["label": String(window.label.prefix(YoopaGroup.maxNameLength)), "days": window.days,
         "start": window.start, "end": window.end]
    }

    private static func cacheKey(for uid: String) -> String { "groupsCache.\(uid)" }

    private static func cachedGroups(for uid: String) -> [YoopaGroup] {
        guard let data = UserDefaults.standard.data(forKey: cacheKey(for: uid)),
              let stored = try? JSONDecoder().decode([String: YoopaGroup].self, from: data) else { return [] }
        return stored.map { key, value in
            var group = value
            group.id = key
            return group
        }
        .sorted { ($0.name.localizedLowercase, $0.id) < ($1.name.localizedLowercase, $1.id) }
    }

    private static func cache(_ groups: [YoopaGroup], for uid: String) {
        let stored = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0) })
        guard let data = try? JSONEncoder().encode(stored) else { return }
        UserDefaults.standard.set(data, forKey: cacheKey(for: uid))
    }
}
