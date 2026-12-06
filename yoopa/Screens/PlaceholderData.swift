import SwiftUI

// TODO: data — Everything in this file is placeholder content from the design.
// Yoopa doesn't track hangout history, events or communities yet. Replace each value
// once the data exists; nothing here is read from or written to Firebase.
enum PlaceholderData {
    // TODO: data — hangout history isn't saved, so monthly counts can't be computed.
    static let hangoutsThisMonth = 12
    // TODO: data — there is no events feature.
    static let eventsAttending = 3
    // TODO: data — there is no events feature.
    static let eventsHosting = 1

    // TODO: data — lifetime stats need saved hangout history.
    static let totalHangouts = 48
    // TODO: data — needs saved hangout durations.
    static let hoursPhoneFree = 61
    // TODO: data — there is no events feature.
    static let eventsAttended = 9
    // TODO: data — there is no events feature.
    static let eventsOrganized = 2
    // TODO: data — there is no communities feature.
    static let communityCount = 2

    struct RecentHangout: Identifiable {
        let id = UUID()
        let name: String
        let detail: String
        let duration: String
    }

    // TODO: data — needs saved hangout history.
    static let recentHangouts = [
        RecentHangout(name: "Sunday crew", detail: "Today · 4 people", duration: "1h 12m"),
        RecentHangout(name: "You & Maya", detail: "Thursday · duo", duration: "48m"),
        RecentHangout(name: "STL Cars & Coffee", detail: "Saturday · event", duration: "2h 05m")
    ]

    struct Community: Identifiable {
        enum Role { case going, hosting }

        let id = UUID()
        let name: String
        let detail: String
        let systemImage: String
        let role: Role
    }

    // TODO: data — there is no communities feature.
    static let communities = [
        Community(name: "STL Cars & Coffee", detail: "214 members · Sat 9am · socials off",
                  systemImage: "car", role: .going),
        Community(name: "Board game night", detail: "32 members · Thu 8pm · all apps off",
                  systemImage: "heart", role: .hosting)
    ]

    // TODO: data — the design's AI prompt card has no ChatGPT/OpenAI integration behind it.
    // These rotate locally until one exists.
    static let prompts = [
        "Everyone names one place they'd go if the group had a free weekend. Pick a winner and actually plan it.",
        "Go around and share the best thing that happened to you this week. No phones for proof.",
        "Everyone picks a song they'd play at the group's road trip. Defend your pick in one sentence.",
        "Plan the group's next hangout right now: day, place, and who's bringing snacks.",
        "Each person tells a story the rest of the group hasn't heard yet."
    ]
}
