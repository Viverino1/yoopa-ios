import CoreLocation
import FirebaseAuth
import FirebaseCore
import Observation
import SwiftUI
import UIKit

nonisolated struct FriendLocation: Decodable, Equatable, Sendable {
    let latitude: Double
    let longitude: Double
    let accuracy: Double
    let updatedAt: Double

    func distance(from ownLocation: CLLocation?) -> Double? {
        guard let ownLocation,
              CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: latitude, longitude: longitude))
        else { return nil }
        return ownLocation.distance(from: CLLocation(latitude: latitude, longitude: longitude))
    }
}

struct Friend: Identifiable, Equatable {
    let id: String
    let name: String
    var location: FriendLocation?
    var pairID: String?
}

private struct Friendship: Decodable {
    let owner: String
    let acceptor: String
    let ownerName: String
    let acceptorName: String
    let removedAt: Double?

    func friend(for user: String) -> Friend {
        if owner == user { return Friend(id: acceptor, name: acceptorName, pairID: "\(owner):\(acceptor)") }
        return Friend(id: owner, name: ownerName, pairID: "\(owner):\(acceptor)")
    }
}

enum FriendsError: LocalizedError {
    case unavailable
    case rejected
    case shareUnavailable
    case alreadyFriends
    case ownInvite

    var errorDescription: String? {
        switch self {
        case .unavailable: "Firebase or your sign-in session is unavailable."
        case .rejected: "Firebase denied the request. This request may already exist or be unavailable."
        case .shareUnavailable: "Could not open the share sheet. Try again when Yoopa is active."
        case .alreadyFriends: "You're already friends."
        case .ownInvite: "That's your own invite. Share it with a friend instead."
        }
    }
}

/// Authenticated Realtime Database REST access, used for friends, invites and locations.
@MainActor
struct FriendsDatabase {
    let uid: String
    let token: String
    let name: String
    let picture: String?

    static func connect(as uid: String) async throws -> Self {
        guard let user = Auth.auth().currentUser, user.uid == uid else { throw FriendsError.unavailable }
        let result = try await user.getIDTokenResult()
        try Task.checkCancellation()
        guard Auth.auth().currentUser?.uid == uid else { throw FriendsError.unavailable }
        return Self(uid: uid, token: result.token,
                    name: result.claims["name"] as? String ?? "Yoopa user",
                    picture: result.claims["picture"] as? String)
    }

    func request(_ path: String, method: String = "GET", body: Any? = nil,
                 query: [URLQueryItem] = []) async throws -> Data {
        try Task.checkCancellation()
        guard Auth.auth().currentUser?.uid == uid,
              let address = FirebaseApp.app()?.options.databaseURL,
              let endpoint = URL(string: address), endpoint.scheme == "https",
              var components = URLComponents(url: endpoint.appending(path: path + ".json"),
                                             resolvingAgainstBaseURL: false) else {
            throw FriendsError.unavailable
        }
        components.queryItems = query + [URLQueryItem(name: "auth", value: token)]
        guard let url = components.url else { throw FriendsError.unavailable }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = method
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: .fragmentsAllowed)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw FriendsError.unavailable }
        guard (200..<300).contains(response.statusCode) else {
            if response.statusCode == 401 || response.statusCode == 403 { throw FriendsError.rejected }
            throw FriendsError.unavailable
        }
        return data
    }

    func read<T: Decodable>(_ type: T.Type, at path: String, query: [URLQueryItem] = []) async throws -> T? {
        let data = try await request(path, query: query)
        return try JSONDecoder().decode(Optional<T>.self, from: data)
    }
}

@Observable
@MainActor
final class FriendsManager {
    private(set) var friends: [Friend] = [] {
        didSet { if oldValue != friends { onLocationsChanged?() } }
    }
    var onLocationsChanged: (() -> Void)?
    private(set) var locationError: String?
    /// False until the first pull finishes, so screens can show a spinner instead of "no friends".
    private(set) var hasLoaded = false
    private(set) var lastPulled: Date?
    var actionError: String?
    private var generation = UUID()
    private var locationRefresh = UUID()

    // MARK: Debug-only simulated friend

    nonisolated static let simulatedID = "debug-simulated-friend"
    /// A fake friend at a fixed coordinate that re-reports a fresh fix on every pull, for testing a hangout alone.
    private(set) var simulated: CLLocationCoordinate2D?

    private func simulatedFriends() -> [Friend] {
#if DEBUG
        guard let simulated else { return [] }
        return [Friend(id: Self.simulatedID, name: "Test Friend",
                       location: FriendLocation(latitude: simulated.latitude, longitude: simulated.longitude,
                                                accuracy: 5, updatedAt: Date.now.timeIntervalSince1970))]
#else
        return []
#endif
    }

    /// Places the simulated friend `meters` north of `origin`, or removes it when `origin` is nil.
    func simulateFriend(near origin: CLLocation?, meters: Double) {
#if DEBUG
        guard let origin else {
            simulated = nil
            friends.removeAll { $0.id == Self.simulatedID }
            return
        }
        simulated = CLLocationCoordinate2D(latitude: origin.coordinate.latitude + meters / 111_320,
                                           longitude: origin.coordinate.longitude)
        friends.removeAll { $0.id == Self.simulatedID }
        friends += simulatedFriends()
#endif
    }

    func reset() {
        simulated = nil
        generation = UUID()
        friends = []
        locationError = nil
        actionError = nil
        hasLoaded = false
        lastPulled = nil
    }

    func refreshLocations(uid: String) async {
        let generation = generation
        let refresh = UUID()
        locationRefresh = refresh
        do {
            let database = try await FriendsDatabase.connect(as: uid)
            async let sent = relationships(database, field: "owner")
            async let received = relationships(database, field: "acceptor")
            let (outgoing, incoming) = try await (sent, received)
            var people: [String: Friend] = [:]
            for relationship in outgoing + incoming where relationship.removedAt == nil {
                let friend = relationship.friend(for: uid)
                people[friend.id] = friend
            }
            let sorted = people.values.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
            guard !Task.isCancelled, self.generation == generation, locationRefresh == refresh else { return }
            friends.removeAll { people[$0.id] == nil && $0.id != Self.simulatedID }
            let locations = await withTaskGroup(of: (Int, FriendLocation?).self) { group in
                for (index, friend) in sorted.enumerated() {
                    group.addTask {
                        let location = try? await database.read(FriendLocation.self, at: "locations/\(friend.id)")
                        return (index, location ?? nil)
                    }
                }
                var result = sorted
                for await (index, location) in group {
                    result[index].location = location
                }
                return result
            }
            guard !Task.isCancelled, self.generation == generation, locationRefresh == refresh else { return }
            friends = locations + simulatedFriends()
            locationError = nil
            hasLoaded = true
            lastPulled = .now
        } catch {
            guard !Task.isCancelled, self.generation == generation, locationRefresh == refresh else { return }
            // Keep the last good list on a transient failure.
            hasLoaded = true
            locationError = "Could not reach Firebase. Retrying…"
        }
    }

    private func relationships(_ database: FriendsDatabase, field: String) async throws -> [Friendship] {
        let uid = database.uid
        let query = [
            URLQueryItem(name: "orderBy", value: "\"\(field)\""),
            URLQueryItem(name: "equalTo", value: "\"\(uid)\"")
        ]
        let records = try await database.read([String: Friendship].self, at: "friendships", query: query)
        return records.map { Array($0.values) } ?? []
    }

    func publishProfile(uid: String) async {
        do {
            let database = try await FriendsDatabase.connect(as: uid)
            if let picture = database.picture, URL(string: picture)?.scheme == "https" {
                // RTDB accepts a JSON string for an individual profile photo.
                _ = try await database.request("profilePhotos/\(uid)", method: "PUT", body: picture)
            } else {
                _ = try await database.request("profilePhotos/\(uid)", method: "DELETE")
            }
        } catch {}
    }

    func saveHangoutAgeBand(_ band: HangoutAgeBand?, uid: String) async throws {
        let database = try await FriendsDatabase.connect(as: uid)
        let path = "hangoutAgeBands/\(uid)"
        if let band {
            _ = try await database.request(path, method: "PUT", body: band.rawValue)
        } else {
            _ = try await database.request(path, method: "DELETE")
        }
    }

    func hangoutAgeBands(friendIDs: [String], uid: String) async -> Set<HangoutAgeBand> {
        guard !friendIDs.isEmpty, let database = try? await FriendsDatabase.connect(as: uid) else { return [] }
        return await withTaskGroup(of: HangoutAgeBand?.self) { group in
            for id in friendIDs {
                group.addTask { try? await database.read(HangoutAgeBand.self, at: "hangoutAgeBands/\(id)") }
            }
            var bands: Set<HangoutAgeBand> = []
            for await band in group {
                if let band { bands.insert(band) }
            }
            return bands
        }
    }

    func photoURL(for friendID: String, uid: String) async -> URL? {
        guard let database = try? await FriendsDatabase.connect(as: uid),
              let value = try? await database.read(String.self, at: "profilePhotos/\(friendID)"),
              let url = URL(string: value), url.scheme == "https" else { return nil }
        return url
    }

    func reusableInvite(uid: String) async throws -> FriendInvite {
        let database = try await FriendsDatabase.connect(as: uid)
        let query = [
            URLQueryItem(name: "orderBy", value: "\"createdAt\""),
            URLQueryItem(name: "limitToLast", value: "1")
        ]
        let latest = try await database.read([String: InvitePreview].self, at: "invites/\(uid)", query: query)
        try Task.checkCancellation()
        guard Auth.auth().currentUser?.uid == uid else { throw FriendsError.unavailable }
        if let (token, record) = latest?.first,
           record.revoked != true,
           Date.now.timeIntervalSince1970 - record.createdAt / 1_000 < 3_600 {
            return FriendInvite(owner: uid, token: token)
        }

        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let invite = FriendInvite(owner: uid, token: token)
        _ = try await database.request(invite.path, method: "PUT", body: [
            "createdAt": [".sv": "timestamp"], "ownerName": database.name
        ])
        try Task.checkCancellation()
        guard Auth.auth().currentUser?.uid == uid else { throw FriendsError.unavailable }
        return invite
    }

    func preview(_ invite: FriendInvite, uid: String) async throws -> InvitePreview {
        guard invite.owner != uid else { throw FriendsError.ownInvite }
        let database = try await FriendsDatabase.connect(as: uid)
        guard let preview = try await database.read(InvitePreview.self, at: invite.path) else {
            throw FriendsError.rejected
        }
        return preview
    }

    func accept(_ invite: FriendInvite, ownerName: String, uid: String) async throws {
        guard !friends.contains(where: { $0.id == invite.owner }) else { throw FriendsError.alreadyFriends }
        let database = try await FriendsDatabase.connect(as: uid)
        _ = try await database.request("friendships/\(invite.owner):\(uid)", method: "PUT", body: [
            "owner": invite.owner, "acceptor": uid, "ownerName": ownerName,
            "acceptorName": database.name, "invite": invite.token,
            "acceptedAt": [".sv": "timestamp"]
        ])
        await refreshLocations(uid: uid)
    }

    func remove(_ friend: Friend, uid: String) async throws {
#if DEBUG
        if friend.id == Self.simulatedID {
            simulated = nil
            friends.removeAll { $0.id == friend.id }
            return
        }
#endif
        guard let pair = friend.pairID else { throw FriendsError.unavailable }
        let database = try await FriendsDatabase.connect(as: uid)
        _ = try await database.request("friendships/\(pair)", method: "PATCH", body: [
            "removedAt": [".sv": "timestamp"]
        ])
        guard Auth.auth().currentUser?.uid == uid else { return }
        locationRefresh = UUID()
        friends.removeAll { $0.id == friend.id }
        await refreshLocations(uid: uid)
    }

}

struct FriendInvite: Identifiable, Equatable {
    let owner: String
    let token: String

    var id: String { token }
    var path: String { "invites/\(owner)/\(token)" }
    var link: String { "yoopa://friend/\(owner)/\(token)" }

    init(owner: String, token: String) {
        self.owner = owner
        self.token = token
    }

    /// Accepts a pasted `yoopa://friend/…` link, with or without surrounding text.
    init?(text: String) {
        guard let range = text.range(of: "yoopa://friend/[A-Za-z0-9]+/[a-f0-9]{32}", options: .regularExpression),
              let url = URL(string: String(text[range])) else { return nil }
        self.init(url: url)
    }

    init?(url: URL) {
        let parts = url.pathComponents
        guard url.scheme == "yoopa", url.host == "friend", parts.count == 3,
              parts[1].range(of: "^[A-Za-z0-9]+$", options: .regularExpression) != nil,
              parts[2].range(of: "^[a-f0-9]{32}$", options: .regularExpression) != nil else { return nil }
        self.init(owner: parts[1], token: parts[2])
    }
}

struct InvitePreview: Decodable {
    let ownerName: String
    let createdAt: Double
    let revoked: Bool?
}

struct ProfilePhoto: View {
    let url: URL?
    var initials: String = ""
    let size: CGFloat

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else if !initials.isEmpty {
                AvatarView(initials: initials, size: size, font: .ui(size * 0.34, .semibold))
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}
