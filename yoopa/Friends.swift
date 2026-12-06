import CoreImage.CIFilterBuiltins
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

    var errorDescription: String? {
        switch self {
        case .unavailable: "Firebase or your sign-in session is unavailable."
        case .rejected: "Firebase denied the request. This request may already exist or be unavailable."
        case .shareUnavailable: "Could not open the share sheet. Try again when Yoopa is active."
        }
    }
}

/// Authenticated Realtime Database REST access, shared by friends and groups.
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
    var actionError: String?
    private var generation = UUID()
    private var locationRefresh = UUID()

    func reset() {
        generation = UUID()
        friends = []
        locationError = nil
        actionError = nil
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
            friends.removeAll { people[$0.id] == nil }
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
            friends = locations
            locationError = nil
        } catch {
            guard !Task.isCancelled, self.generation == generation, locationRefresh == refresh else { return }
            friends = []
            locationError = "Could not refresh friends."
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

    func publishProfilePhoto(uid: String) async {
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
        guard invite.owner != uid else { throw FriendsError.rejected }
        let database = try await FriendsDatabase.connect(as: uid)
        guard let preview = try await database.read(InvitePreview.self, at: invite.path) else {
            throw FriendsError.rejected
        }
        return preview
    }

    func accept(_ invite: FriendInvite, ownerName: String, uid: String) async throws {
        let database = try await FriendsDatabase.connect(as: uid)
        _ = try await database.request("friendships/\(invite.owner):\(uid)", method: "PUT", body: [
            "owner": invite.owner, "acceptor": uid, "ownerName": ownerName,
            "acceptorName": database.name, "invite": invite.token,
            "acceptedAt": [".sv": "timestamp"]
        ])
        await refreshLocations(uid: uid)
    }

    func remove(_ friend: Friend, uid: String) async throws {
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

struct FriendsSections: View {
    let manager: FriendsManager
    let locationManager: LocationUploadManager
    let proximity: ProximityMonitor
    let uid: String
    @Binding var pendingInvite: FriendInvite?
    @Binding var qrInvite: FriendInvite?
    @State private var invitePreview: InvitePreview?
    @State private var isBusy = false
    var body: some View {
        Section("Friends") {
            if let error = manager.locationError {
                Text(error).foregroundStyle(.secondary)
            } else if manager.friends.isEmpty {
                Text("No friends yet").foregroundStyle(.secondary)
            }
            ForEach(manager.friends) { friend in
                NavigationLink {
                    FriendDetailsView(manager: manager, locationManager: locationManager, uid: uid, friendID: friend.id)
                } label: {
                    HStack {
                        Text(friend.name)
                        Spacer()
                        if proximity.nearbySince[friend.id] != nil {
                            Text("Nearby").foregroundStyle(.green)
                        } else if let meters = friend.location?.distance(from: locationManager.latestLocation) {
                            Text("\(meters, format: .number.precision(.fractionLength(0))) m away")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        } else {
                            Text("Distance unavailable").foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }

        Section {
            Button("Invite friends") {
                perform { qrInvite = try await manager.reusableInvite(uid: uid) }
            }
            .disabled(isBusy)
        }
        .task(id: pendingInvite) {
            invitePreview = nil
            guard let invite = pendingInvite else { return }
            do {
                let preview = try await manager.preview(invite, uid: uid)
                guard !Task.isCancelled, invite == pendingInvite else { return }
                invitePreview = preview
            } catch {
                guard !Task.isCancelled, invite == pendingInvite else { return }
                pendingInvite = nil
                manager.actionError = "This invite cannot be opened. It may have expired."
            }
        }
        .confirmationDialog("Accept friend invite?", isPresented: Binding(
            get: { invitePreview != nil }, set: { if !$0 { invitePreview = nil } }
        ), presenting: invitePreview) { preview in
            Button("Accept and share location") {
                guard let invite = pendingInvite else { return }
                pendingInvite = nil
                perform { try await manager.accept(invite, ownerName: preview.ownerName, uid: uid) }
            }
            Button("Cancel", role: .cancel) { pendingInvite = nil }
        } message: { preview in
            Text("You and \(preview.ownerName) will be able to see each other’s latest location.")
        }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do { try await operation() }
            catch {
                guard Auth.auth().currentUser?.uid == uid else { return }
                manager.actionError = (error as? FriendsError)?.errorDescription ?? "Could not complete the request."
            }
        }
    }
}


private struct FriendDetailsView: View {
    let manager: FriendsManager
    let locationManager: LocationUploadManager
    let uid: String
    let friendID: String
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingRemoval = false
    @State private var isRemoving = false
    @State private var removalError: String?
    @State private var photoURL: URL?

    private var friend: Friend? { manager.friends.first { $0.id == friendID } }

    var body: some View {
        Form {
            if let friend {
                Section {
                    HStack(spacing: 12) {
                        ProfilePhoto(url: photoURL, size: 58)
                        Text(friend.name).font(.headline)
                    }
                }
                Section("Last known location") {
                    if let location = friend.location {
                        LabeledContent("Latitude", value: location.latitude.formatted(.number.precision(.fractionLength(6))))
                        LabeledContent("Longitude", value: location.longitude.formatted(.number.precision(.fractionLength(6))))
                        LabeledContent("Accuracy", value: "\(location.accuracy.formatted(.number.precision(.fractionLength(0)))) m")
                        if let meters = location.distance(from: locationManager.latestLocation) {
                            LabeledContent("Distance", value: "\(meters.formatted(.number.precision(.fractionLength(0)))) m")
                        }
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            let seconds = max(0, Int(context.date.timeIntervalSince1970 - location.updatedAt))
                            LabeledContent("Updated", value: "\(seconds)s ago")
                                .monospacedDigit()
                        }
                    } else {
                        Text("Location unavailable").foregroundStyle(.secondary)
                    }
                }
                Section {
                    Button("Remove friend", role: .destructive) { confirmingRemoval = true }
                        .disabled(isRemoving)
                    if let removalError {
                        Text(removalError).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("This friendship is no longer available.").foregroundStyle(.secondary)
            }
        }
        .task(id: friend?.id) {
            guard friend != nil else { photoURL = nil; return }
            photoURL = await manager.photoURL(for: friendID, uid: uid)
        }
        .navigationTitle(friend?.name ?? "Friend")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Remove friend?", isPresented: $confirmingRemoval, presenting: friend) { friend in
            Button("Remove friend", role: .destructive) { remove(friend) }
            Button("Cancel", role: .cancel) {}
        } message: { friend in
            Text("You and \(friend.name) will lose access to each other’s location.")
        }
    }

    private func remove(_ friend: Friend) {
        isRemoving = true
        removalError = nil
        Task {
            defer { isRemoving = false }
            do {
                try await manager.remove(friend, uid: uid)
                dismiss()
            } catch {
                removalError = "Could not remove this friend. Try again."
            }
        }
    }
}

struct InviteQRCodeView: View {
    let invite: FriendInvite
    @Environment(\.dismiss) private var dismiss
    @State private var shareError: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if let image = qrCode {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(20)
                        .frame(maxWidth: 280)
                        .background(.white)
                        .accessibilityLabel("Yoopa invite QR code")
                    Text("Invite links expire 12 hours after creation. Anyone who accepts can see your latest location.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Could not display this QR code.")
                }
                Button("Send invite link") {
                    do {
                        try sendInviteLink()
                    } catch {
                        shareError = error.localizedDescription
                    }
                }
                .buttonStyle(.borderedProminent)
                if let shareError {
                    Text(shareError).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding()
            .navigationTitle("Invite friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done") { dismiss() }
            }
        }
    }

    private func sendInviteLink() throws {
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })?.keyWindow,
              var presenter = window.rootViewController else {
            throw FriendsError.shareUnavailable
        }
        while let presented = presenter.presentedViewController {
            guard !presented.isBeingDismissed, !presented.isBeingPresented else {
                throw FriendsError.shareUnavailable
            }
            presenter = presented
        }
        guard let sourceView = presenter.viewIfLoaded, sourceView.window != nil else {
            throw FriendsError.shareUnavailable
        }
        let sheet = UIActivityViewController(activityItems: [invite.link], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = sourceView
        sheet.popoverPresentationController?.sourceRect = CGRect(
            x: sourceView.bounds.midX, y: sourceView.bounds.midY, width: 1, height: 1
        )
        presenter.present(sheet, animated: true)
    }

    private var qrCode: UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(invite.link.utf8)
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}


struct ProfilePhoto: View {
    let url: URL?
    let size: CGFloat

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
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
