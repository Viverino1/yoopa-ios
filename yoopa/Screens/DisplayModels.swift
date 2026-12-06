import CoreLocation
import SwiftUI

/// A person as the screens draw them: initials avatar, with "You" for the signed-in user.
struct PersonChip: Identifiable, Hashable {
    let id: String
    let name: String
    var isMe = false

    var initials: String { isMe ? "You" : Initials.from(name) }
    var firstName: String { isMe ? "You" : Initials.firstName(name) }
}

/// The live hangout as the map, Friends tab and Live screen draw it.
struct HangoutCard: Identifiable, Equatable {
    struct Departure: Equatable, Hashable {
        let person: PersonChip
        let leftAt: Date
    }

    var id: String { "current" }
    /// "You & Maya", "Maya & Jordan", "Maya, Jordan +2".
    let name: String
    /// Everyone present: you first, then friends longest-present first.
    let people: [PersonChip]
    var departures: [Departure] = []
    /// The longest time anyone has been with you.
    let since: Date
    let latitude: Double
    let longitude: Double
    let colors: [Color]
    /// "all apps locked", "apps unlocked", etc.
    var lockStatus: String

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

extension HangoutCard {
    init(hangout: Hangout, locked: Bool, blockingAuthorized: Bool) {
        let friends = hangout.people.map { PersonChip(id: $0.id, name: $0.name) }
        let firstNames = friends.map(\.firstName)
        let name: String = switch firstNames.count {
        case 1: "You & \(firstNames[0])"
        case 2: "\(firstNames[0]) & \(firstNames[1])"
        case 3: "\(firstNames[0]), \(firstNames[1]) & \(firstNames[2])"
        default: "\(firstNames[0]), \(firstNames[1]) +\(firstNames.count - 2)"
        }
        let ids = friends.map(\.id).sorted().joined()
        self.init(
            name: name,
            people: [PersonChip(id: "me", name: "You", isMe: true)] + friends,
            departures: hangout.departures.map { Departure(person: PersonChip(id: $0.key, name: $0.value.name), leftAt: $0.value.at) },
            since: hangout.since, latitude: hangout.latitude, longitude: hangout.longitude,
            colors: GlowPalette(id: ids, isDuo: friends.count == 1).colors,
            lockStatus: !blockingAuthorized ? "Screen Time is off" : locked ? "all apps locked" : "apps unlocked"
        )
    }
}

/// A friend shown alone (grey) on the map.
struct FriendPin: Identifiable, Equatable {
    let id: String
    let name: String
    let latitude: Double
    let longitude: Double
    var isNearby = false

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

enum Elapsed {
    /// "42m", "1h 12m" for labels and lists.
    static func short(since start: Date, now: Date = .now) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(start) / 60))
        if minutes < 60 { return "\(minutes)m" }
        return "\(minutes / 60)h \(String(format: "%02d", minutes % 60))m"
    }

    /// "42:18" or "1:02:18" for the Live timer.
    static func clock(since start: Date, now: Date = .now) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        let (hours, minutes, secs) = (seconds / 3600, (seconds % 3600) / 60, seconds % 60)
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, secs) }
        return String(format: "%02d:%02d", minutes, secs)
    }

    static func minutes(since start: Date, now: Date = .now) -> Int {
        max(0, Int(now.timeIntervalSince(start) / 60))
    }
}
