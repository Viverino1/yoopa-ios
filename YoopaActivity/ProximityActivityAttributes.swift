import ActivityKit
import Foundation

/// Shared by the app and the YoopaActivity widget. Keep both copies identical.
nonisolated struct ProximityActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        /// First names of every friend within 50 m, e.g. "Maya, Jordan".
        let friendNames: String
        let friendCount: Int
        /// When the longest-present friend arrived. The timer counts up from here.
        let togetherSince: Date
        let appsLocked: Bool
    }
}
