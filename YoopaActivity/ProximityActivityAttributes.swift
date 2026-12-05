import ActivityKit

struct ProximityActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var nearbyCount: Int?
    }
}
