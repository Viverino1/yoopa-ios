import CoreLocation
import FirebaseAuth
import Observation
import SwiftUI

// MARK: - Models

/// An event at a fixed place and time. While you're inside its circle during that time, your apps
/// lock and your time there is recorded.
///
/// Firebase: `events/{id}`, joined through `eventInvites/{id}/{token}`, members in
/// `eventMembers/{id}/{uid}`, your list in `userEvents/{uid}`, and time spent in `eventAttendance/{id}/{uid}`.
nonisolated struct YoopaEvent: Identifiable, Equatable, Sendable {
    let id: String
    let owner: String
    let ownerName: String
    let name: String
    let latitude: Double
    let longitude: Double
    let radius: Double
    /// Milliseconds since 1970, like Firebase server timestamps.
    let startsAt: Double
    let endsAt: Double
    let inviteToken: String

    var start: Date { Date(timeIntervalSince1970: startsAt / 1000) }
    var end: Date { Date(timeIntervalSince1970: endsAt / 1000) }
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
    var invite: EventInvite { EventInvite(eventID: id, token: inviteToken) }

    func isLive(at now: Date = .now) -> Bool { start <= now && now < end }
    func isOver(at now: Date = .now) -> Bool { now >= end }

    func distance(from location: CLLocation?) -> Double? {
        location?.distance(from: CLLocation(latitude: latitude, longitude: longitude))
    }

    /// "Sat, Dec 6 · 7:00 – 9:00 PM", spanning days when needed.
    var timeText: String {
        let sameDay = Calendar.current.isDate(start, inSameDayAs: end)
        let day = start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        let from = start.formatted(date: .omitted, time: .shortened)
        let to = sameDay ? end.formatted(date: .omitted, time: .shortened)
            : end.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
        return "\(day) · \(from) – \(to)"
    }
}

private nonisolated struct EventRecord: Decodable, Sendable {
    let owner: String
    let ownerName: String
    let name: String
    let latitude: Double
    let longitude: Double
    let radius: Double
    let startsAt: Double
    let endsAt: Double
    let inviteToken: String

    func event(id: String) -> YoopaEvent {
        YoopaEvent(id: id, owner: owner, ownerName: ownerName, name: name, latitude: latitude,
                   longitude: longitude, radius: radius, startsAt: startsAt, endsAt: endsAt, inviteToken: inviteToken)
    }
}

/// One person's attendance as stored in `eventAttendance/{event}/{uid}`.
nonisolated struct EventAttendee: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    /// Total seconds inside the event, across every visit.
    let seconds: Double
    let present: Bool
    let updatedAt: Double
    let joined: Bool
}

private nonisolated struct AttendanceRecord: Decodable, Sendable {
    let name: String
    let seconds: Double
    let present: Bool
    let updatedAt: Double
}

private nonisolated struct MemberRecord: Decodable, Sendable {
    let name: String
}

nonisolated struct EventInvite: Identifiable, Equatable, Sendable {
    let eventID: String
    let token: String

    var id: String { "\(eventID)/\(token)" }
    var path: String { "eventInvites/\(eventID)/\(token)" }
    var link: String { "yoopa://event/\(eventID)/\(token)" }

    init(eventID: String, token: String) {
        self.eventID = eventID
        self.token = token
    }

    /// Accepts a pasted `yoopa://event/…` link, with or without surrounding text.
    init?(text: String) {
        guard let range = text.range(of: "yoopa://event/[a-f0-9]{32}/[a-f0-9]{32}", options: .regularExpression),
              let url = URL(string: String(text[range])) else { return nil }
        self.init(url: url)
    }

    init?(url: URL) {
        let parts = url.pathComponents
        guard url.scheme == "yoopa", url.host == "event", parts.count == 3,
              parts[1].range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil,
              parts[2].range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil else { return nil }
        self.init(eventID: parts[1], token: parts[2])
    }
}

nonisolated struct EventInvitePreview: Decodable, Equatable, Sendable {
    let eventName: String
    let ownerName: String
    let startsAt: Double
    let endsAt: Double

    var start: Date { Date(timeIntervalSince1970: startsAt / 1000) }
    var end: Date { Date(timeIntervalSince1970: endsAt / 1000) }
}

enum EventsError: LocalizedError {
    case alreadyJoined
    case ended
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .alreadyJoined: "You've already joined this event."
        case .ended: "This event has already ended."
        case let .invalid(message): message
        }
    }
}

private func randomID() -> String {
    UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
}

// MARK: - Firebase

/// Your events in Firebase: create, invite, join, leave, and attendance uploads.
@Observable
@MainActor
final class EventsManager {
    private(set) var events: [YoopaEvent] = [] {
        didSet { if oldValue != events { onEventsChanged?() } }
    }
    private(set) var hasLoaded = false
    private(set) var loadError: String?
    private(set) var lastPulled: Date?
    /// Event ID → everyone who joined, with their recorded time. Loaded by the detail screen.
    private(set) var attendees: [String: [EventAttendee]] = [:]
    var actionError: String?
    var onEventsChanged: (() -> Void)?
    private var generation = UUID()

    func reset() {
        generation = UUID()
        events = []
        attendees = [:]
        hasLoaded = false
        loadError = nil
        lastPulled = nil
        actionError = nil
    }

    func event(_ id: String) -> YoopaEvent? { events.first { $0.id == id } }

    /// Reads `userEvents/{uid}` and then every event in it.
    func refresh(uid: String) async {
        let generation = generation
        do {
            let database = try await FriendsDatabase.connect(as: uid)
            let joined = try await database.read([String: Double].self, at: "userEvents/\(uid)") ?? [:]
            let results = await withTaskGroup(of: (String, Result<EventRecord?, Error>).self) { group in
                for id in joined.keys {
                    group.addTask {
                        do { return (id, .success(try await database.read(EventRecord.self, at: "events/\(id)"))) }
                        catch { return (id, .failure(error)) }
                    }
                }
                var all: [(String, Result<EventRecord?, Error>)] = []
                for await result in group { all.append(result) }
                return all
            }
            guard self.generation == generation else { return }
            var loaded: [YoopaEvent] = []
            for (id, result) in results {
                switch result {
                case let .success(record?):
                    loaded.append(record.event(id: id))
                case .success(nil), .failure(FriendsError.rejected):
                    // Deleted by its host (or you were removed): forget it.
                    _ = try? await database.request("userEvents/\(uid)/\(id)", method: "DELETE")
                case .failure:
                    // Transient: keep what we had.
                    if let previous = event(id) { loaded.append(previous) }
                }
            }
            guard self.generation == generation else { return }
            events = loaded.sorted { ($0.start, $0.name) < ($1.start, $1.name) }
            hasLoaded = true
            loadError = nil
            lastPulled = .now
        } catch {
            guard self.generation == generation else { return }
            hasLoaded = true
            loadError = "Could not reach Firebase. Retrying…"
        }
    }

    func create(name: String, coordinate: CLLocationCoordinate2D, radius: Double,
                start: Date, end: Date, uid: String) async throws -> YoopaEvent {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw EventsError.invalid("Give your event a name.") }
        guard end > start else { throw EventsError.invalid("The event has to end after it starts.") }
        guard end > .now else { throw EventsError.invalid("The event has to end in the future.") }
        guard end.timeIntervalSince(start) <= 7 * 86_400 else { throw EventsError.invalid("Events can last up to 7 days.") }
        let database = try await FriendsDatabase.connect(as: uid)
        let id = randomID(), token = randomID()
        let startsAt = (start.timeIntervalSince1970 * 1000).rounded(), endsAt = (end.timeIntervalSince1970 * 1000).rounded()
        let event = YoopaEvent(id: id, owner: uid, ownerName: database.name, name: String(trimmed.prefix(80)),
                               latitude: coordinate.latitude, longitude: coordinate.longitude, radius: radius,
                               startsAt: startsAt, endsAt: endsAt, inviteToken: token)
        _ = try await database.request("events/\(id)", method: "PUT", body: [
            "owner": uid, "ownerName": event.ownerName, "name": event.name,
            "latitude": event.latitude, "longitude": event.longitude, "radius": radius,
            "startsAt": startsAt, "endsAt": endsAt, "inviteToken": token, "createdAt": [".sv": "timestamp"]
        ])
        // Members only: the host joins first, then publishes the invite others use.
        _ = try await database.request("eventMembers/\(id)/\(uid)", method: "PUT", body: [
            "name": database.name, "joinedAt": [".sv": "timestamp"]
        ])
        _ = try await database.request("userEvents/\(uid)/\(id)", method: "PUT", body: [".sv": "timestamp"])
        _ = try await database.request(event.invite.path, method: "PUT", body: [
            "eventName": event.name, "ownerName": event.ownerName, "startsAt": startsAt, "endsAt": endsAt,
            "createdAt": [".sv": "timestamp"]
        ])
        events = (events + [event]).sorted { ($0.start, $0.name) < ($1.start, $1.name) }
        return event
    }

    func preview(_ invite: EventInvite, uid: String) async throws -> EventInvitePreview {
        guard event(invite.eventID) == nil else { throw EventsError.alreadyJoined }
        let database = try await FriendsDatabase.connect(as: uid)
        guard let preview = try await database.read(EventInvitePreview.self, at: invite.path) else {
            throw FriendsError.rejected
        }
        guard preview.end > .now else { throw EventsError.ended }
        return preview
    }

    func join(_ invite: EventInvite, uid: String) async throws {
        guard event(invite.eventID) == nil else { throw EventsError.alreadyJoined }
        let database = try await FriendsDatabase.connect(as: uid)
        _ = try await database.request("eventMembers/\(invite.eventID)/\(uid)", method: "PUT", body: [
            "name": database.name, "joinedAt": [".sv": "timestamp"], "invite": invite.token
        ])
        _ = try await database.request("userEvents/\(uid)/\(invite.eventID)", method: "PUT", body: [".sv": "timestamp"])
        await refresh(uid: uid)
    }

    /// Members leave; the host deletes the event for everyone.
    func leave(_ event: YoopaEvent, uid: String) async throws {
        let database = try await FriendsDatabase.connect(as: uid)
        if event.owner == uid {
            // Child nodes first: their rules check the host against the event itself.
            for path in ["eventInvites", "eventAttendance", "eventMembers"] {
                _ = try await database.request("\(path)/\(event.id)", method: "DELETE")
            }
            _ = try await database.request("events/\(event.id)", method: "DELETE")
        } else {
            _ = try await database.request("eventMembers/\(event.id)/\(uid)", method: "DELETE")
        }
        _ = try? await database.request("userEvents/\(uid)/\(event.id)", method: "DELETE")
        events.removeAll { $0.id == event.id }
        attendees[event.id] = nil
    }

    /// Everyone who joined, with the time each has spent there (longest first).
    func loadAttendees(for event: YoopaEvent, uid: String) async {
        guard let database = try? await FriendsDatabase.connect(as: uid) else { return }
        async let memberRecords = database.read([String: MemberRecord].self, at: "eventMembers/\(event.id)")
        async let attendanceRecords = database.read([String: AttendanceRecord].self, at: "eventAttendance/\(event.id)")
        guard let members = try? await memberRecords ?? [:] else { return }
        let attendance = (try? await attendanceRecords ?? [:]) ?? [:]
        var people: [String: EventAttendee] = [:]
        for (id, record) in attendance {
            people[id] = EventAttendee(id: id, name: record.name, seconds: record.seconds, present: record.present,
                                       updatedAt: record.updatedAt, joined: members[id] != nil)
        }
        for (id, member) in members where people[id] == nil {
            people[id] = EventAttendee(id: id, name: member.name, seconds: 0, present: false, updatedAt: 0, joined: true)
        }
        attendees[event.id] = people.values.sorted { ($0.present ? 1 : 0, $0.seconds, $1.name) > ($1.present ? 1 : 0, $1.seconds, $0.name) }
    }

    func uploadAttendance(eventID: String, seconds: Double, present: Bool, uid: String) async {
        guard event(eventID) != nil, let database = try? await FriendsDatabase.connect(as: uid) else { return }
        _ = try? await database.request("eventAttendance/\(eventID)/\(uid)", method: "PUT", body: [
            "name": database.name, "seconds": seconds.rounded(), "present": present,
            "updatedAt": [".sv": "timestamp"]
        ])
    }
}

// MARK: - Presence

/// Your time at each event, kept on this phone and mirrored to Firebase.
///
/// Inside means within the event's radius while it's happening. Leaving and coming back adds a new
/// visit to the same total. A missed reading doesn't end a visit; 90 s without a fix inside does,
/// and the visit is counted only up to the last fix that was inside.
@Observable
@MainActor
final class EventPresence {
    nonisolated struct Visit: Codable, Equatable, Sendable {
        /// Seconds from finished visits.
        var completed: Double = 0
        /// The visit in progress, if you're there now.
        var currentStart: Date?
        var lastInside: Date?

        func total(now: Date) -> Double {
            completed + (currentStart.map { max(0, now.timeIntervalSince($0)) } ?? 0)
        }

        /// Total up to the last fix that was inside, for uploads.
        var confirmedTotal: Double {
            completed + (currentStart.flatMap { start in lastInside.map { max(0, $0.timeIntervalSince(start)) } } ?? 0)
        }
    }

    private(set) var visits: [String: Visit] = [:]
    /// Called when time at an event changes enough to upload: (event ID, total seconds, present).
    var onAttendance: ((String, Double, Bool) -> Void)?
    /// Called on arrival and departure: (title, body).
    var onNotify: ((String, String) -> Void)?
    private var accountID: String?
    private var lastUpload: [String: Date] = [:]

    static let gracePeriod: TimeInterval = 90
    static let uploadInterval: TimeInterval = 30
    /// Extra distance before a visit ends, so GPS jitter at the edge doesn't split it.
    static let exitMargin: Double = 15

    /// Events you're at right now.
    var presentIDs: Set<String> {
        Set(visits.compactMap { $0.value.currentStart == nil ? nil : $0.key })
    }

    func visit(_ eventID: String) -> Visit? { visits[eventID] }

    func setAccount(_ uid: String?) {
        guard uid != accountID else { return }
        accountID = uid
        lastUpload = [:]
        visits = [:]
        if let uid, let data = UserDefaults.standard.data(forKey: "eventVisits.\(uid)"),
           let saved = try? JSONDecoder().decode([String: Visit].self, from: data) {
            visits = saved
        }
    }

    func update(events: [YoopaEvent], own: CLLocation?, enabled: Bool, now: Date = .now) {
        guard accountID != nil else { return }
        let ownValid = enabled && own.map {
            abs(now.timeIntervalSince($0.timestamp)) < 60 && (0...100).contains($0.horizontalAccuracy)
        } ?? false
        var next = visits
        // Forget events you left or that were deleted.
        for id in next.keys where !events.contains(where: { $0.id == id }) { next[id] = nil }

        for event in events {
            var visit = next[event.id] ?? Visit()
            let wasInside = visit.currentStart != nil
            if event.isLive(at: now), ownValid, let own, let distance = event.distance(from: own) {
                let inside = distance <= event.radius + (wasInside ? Self.exitMargin : 0)
                if inside {
                    if !wasInside {
                        visit.currentStart = now
                        onNotify?("You're at \(event.name)",
                                  "Your apps are locked while you're here, and your time is being recorded.")
                    }
                    visit.lastInside = now
                } else if wasInside {
                    close(&visit, at: now)
                    onNotify?("You left \(event.name)", "\(Self.duration(visit.completed)) there so far.")
                }
            } else if wasInside {
                // Event ended, location paused, or no fresh fix for a while.
                let last = visit.lastInside ?? now
                if !event.isLive(at: now) || !enabled || now.timeIntervalSince(last) > Self.gracePeriod {
                    close(&visit, at: min(last, event.end))
                    if !event.isLive(at: now) {
                        onNotify?("\(event.name) has ended", "You were there for \(Self.duration(visit.completed)). Apps unlocked.")
                    }
                }
            }
            if visit != Visit() || next[event.id] != nil { next[event.id] = visit }

            let isInside = visit.currentStart != nil
            let due = now.timeIntervalSince(lastUpload[event.id] ?? .distantPast) >= Self.uploadInterval
            if isInside != wasInside || (isInside && due) {
                lastUpload[event.id] = now
                onAttendance?(event.id, visit.confirmedTotal, isInside)
            }
        }
        if next != visits {
            visits = next
            persist()
        }
    }

    private func close(_ visit: inout Visit, at end: Date) {
        if let start = visit.currentStart { visit.completed += max(0, end.timeIntervalSince(start)) }
        visit.currentStart = nil
        visit.lastInside = nil
    }

    private func persist() {
        guard let accountID, let data = try? JSONEncoder().encode(visits) else { return }
        UserDefaults.standard.set(data, forKey: "eventVisits.\(accountID)")
    }

    static func duration(_ seconds: Double) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 1 { return "\(Int(seconds))s" }
        if minutes < 60 { return "\(minutes)m" }
        return "\(minutes / 60)h \(String(format: "%02d", minutes % 60))m"
    }
}
