import SwiftUI

// TODO: data — communities and events don't exist in Firebase yet. These are the design's
// placeholder rows for the Events tab, plus the local conversation prompts on the Live screen.
enum PlaceholderData {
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

    /// Conversation starters shown on the Live screen. They rotate locally.
    static let prompts = [
        "Everyone names one place they'd go if you all had a free weekend. Pick a winner and actually plan it.",
        "Go around and share the best thing that happened to you this week. No phones for proof.",
        "Everyone picks a song for a road trip together. Defend your pick in one sentence.",
        "Plan your next hangout right now: day, place, and who's bringing snacks.",
        "Each person tells a story the others haven't heard yet."
    ]
}
