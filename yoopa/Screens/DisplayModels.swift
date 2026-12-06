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

/// One live hangout on the map, in "Active now" and on the Live screen.
struct HangoutCard: Identifiable, Equatable {
    struct Departure: Equatable, Hashable {
        let person: PersonChip
        let leftAt: Date
    }

    let id: String
    let groupID: String
    let name: String
    let people: [PersonChip]
    var departures: [Departure] = []
    let since: Date
    let latitude: Double
    let longitude: Double
    let includesMe: Bool
    let colors: [Color]
    /// "all apps locked", "paused for Class", etc.
    var lockStatus: String

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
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

/// A row in "Your groups".
struct GroupRowModel: Identifiable, Equatable {
    enum State: Equatable { case live(hangoutID: String), invited, idle }

    let id: String
    let name: String
    let subtitle: String
    let palette: [Color]
    let variant: Int
    let state: State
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

enum NoLockFormat {
    private static let dayLetters = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

    /// "Class · Mon–Fri 9–3"
    static func summary(_ window: NoLockWindow) -> String {
        "\(window.label) · \(days(window.days)) \(time(window.start))–\(time(window.end))"
    }

    static func days(_ mask: Int) -> String {
        if mask == 0b1111111 { return "Every day" }
        if mask == 0b0111110 { return "Mon–Fri" }
        if mask == 0b1000001 { return "Weekends" }
        return (0..<7).filter { mask & (1 << $0) != 0 }.map { dayLetters[$0] }.joined(separator: ", ")
    }

    /// 540 → "9", 570 → "9:30", 900 → "3", 1440 → "12".
    static func time(_ minutes: Int) -> String {
        let hour = (minutes / 60) % 24
        let twelve = hour % 12 == 0 ? 12 : hour % 12
        return minutes % 60 == 0 ? "\(twelve)" : "\(twelve):\(String(format: "%02d", minutes % 60))"
    }
}
