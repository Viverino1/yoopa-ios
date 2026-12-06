import CoreLocation
import FirebaseAuth
import FirebaseCore
import Foundation
import MapKit

nonisolated enum HangoutAgeBand: String, CaseIterable, Codable, Hashable, Sendable {
    case child, teen, youngAdult, adult

    init(age: Int) {
        switch age {
        case ..<13: self = .child
        case ..<18: self = .teen
        case ..<25: self = .youngAdult
        default: self = .adult
        }
    }

    var label: String {
        switch self {
        case .child: "under 13"
        case .teen: "13–17"
        case .youngAdult: "18–24"
        case .adult: "25+"
        }
    }
}

enum HangoutPlace: String, CaseIterable, Identifiable {
    case automatic = "Nearby places"
    case park = "Park"
    case school = "School"
    case college = "College"
    case home = "Home"
    case library = "Library"
    case cafe = "Café"

    var id: Self { self }

    static func nearby(_ location: CLLocation?) async -> Self? {
        guard let location, abs(location.timestamp.timeIntervalSinceNow) < 60,
              (0...100).contains(location.horizontalAccuracy) else { return nil }
        let request = MKLocalPointsOfInterestRequest(center: location.coordinate, radius: 125)
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [
            .park, .school, .university, .library, .cafe,
        ])
        guard let response = try? await MKLocalSearch(request: request).start(),
              let closest = response.mapItems.min(by: {
                  location.distance(from: $0.location) < location.distance(from: $1.location)
              }),
              location.distance(from: closest.location) <= 100 else { return nil }
        switch closest.pointOfInterestCategory {
        case .park: return .park
        case .school: return .school
        case .university: return .college
        case .library: return .library
        case .cafe: return .cafe
        default: return nil
        }
    }
}

struct HangoutIdeaContext {
    let people: Int
    let place: HangoutPlace?
    let ages: Set<HangoutAgeBand>

    func localIdea(index: Int) -> String {
        var ideas = switch place {
        case .park:
            ["Take a short walk together and see who can spot three things the others missed.",
             "Pick a color and see who can find the most things in that color without leaving the path."]
        case .school, .college:
            ["Take turns sharing one surprising thing you learned this week. Everyone gets one guess at which class it came from.",
             "Invent a new campus tradition and let everyone add one rule."]
        case .home:
            ["Build a story one sentence at a time. Everyone has to bring back one detail from an earlier turn.",
             "Play charades with things you can see in the room. Take turns acting and guessing."]
        case .library, .cafe:
            ["Quietly take turns recommending a book, song, or show that fits the mood today.",
             "Pick a word you can see nearby. Each person has a minute to invent a short story around it."]
        case .automatic, nil:
            [people == 2 ? "Take turns asking each other a question you’ve never asked before."
                         : "Go around the group and share a harmless fact nobody here knows about you.",
             "Pick an ordinary object nearby and take turns pitching a ridiculous new use for it."]
        }
        if ages.contains(.child) {
            ideas.insert("Play I Spy using things everyone can see from where you’re sitting.", at: 0)
        } else if ages.contains(.teen) {
            ideas.insert("Invent a fictional school club together. Take turns picking its name, mascot, and first meeting activity.", at: 0)
        }
        if people >= 4 {
            ideas.append("Split into pairs. Each pair has a minute to invent a riddle for the others.")
        }
        return ideas[index % ideas.count]
    }

}

enum HangoutIdeaService {
    static func idea(for context: HangoutIdeaContext, variation: Int, uid: String) async -> String? {
        guard let user = Auth.auth().currentUser, user.uid == uid,
              let project = FirebaseApp.app()?.options.projectID,
              let url = URL(string: "https://us-central1-\(project).cloudfunctions.net/hangoutIdea"),
              let token = try? await user.getIDToken(), !Task.isCancelled else { return nil }

        var data: [String: Any] = [
            "people": context.people,
            "ages": context.ages.map(\.rawValue).sorted(),
            "variation": variation,
        ]
        if let place = context.place { data["place"] = place.rawValue }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 12
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["data": data])
        guard let (body, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let decoded = try? JSONDecoder().decode(Completion.self, from: body) else { return nil }
        return decoded.result.idea
    }

    private struct Completion: Decodable {
        struct Result: Decodable { let idea: String }
        let result: Result
    }
}
