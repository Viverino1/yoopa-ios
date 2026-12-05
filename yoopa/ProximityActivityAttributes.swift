import ActivityKit
import Foundation

nonisolated struct ProximityActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        let friendName: String
        let distanceMeters: Int
        let togetherSince: Date?
    }
}
