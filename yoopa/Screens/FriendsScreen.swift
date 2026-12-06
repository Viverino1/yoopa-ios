import CoreImage.CIFilterBuiltins
import CoreLocation
import MapKit
import SwiftUI
import UIKit

/// Friends tab: who's with you right now, quick stats, and everyone you share your location with.
struct FriendsScreen: View {
    let friends: FriendsManager
    let locations: LocationUploadManager
    let proximity: ProximityMonitor
    let uid: String
    var onAddFriend: () -> Void = {}
    var onOpenLive: () -> Void = {}

    var body: some View {
        List {
            Section {
                StatsRow(friendCount: friends.friends.count, nearbyCount: proximity.nearbySince.count,
                         hangoutsThisMonth: hangoutsThisMonth)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }

            Section {
                if let hangout = proximity.hangout {
                    Button(action: onOpenLive) {
                        LiveHangoutRow(card: HangoutCard(hangout: hangout, locked: proximity.appsLocked,
                                                         blockingAuthorized: proximity.blockingAuthorized))
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("No one's with you right now. When a friend is within 50 m, Yoopa alerts you and locks your apps until you part ways.")
                        .font(.ui(14))
                        .foregroundStyle(.secondary)
                }
            } header: {
                Label("Live now", systemImage: "dot.radiowaves.left.and.right")
                    .foregroundStyle(.ypTealText)
            }
            .listRowBackground(Color.ypSurface)

            Section {
                if !friends.hasLoaded && friends.friends.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading friends…").foregroundStyle(.secondary)
                    }
                } else if friends.friends.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("No friends yet. Show your QR code or send your invite link. Anyone who opens it becomes your friend.")
                            .font(.ui(14))
                            .foregroundStyle(.secondary)
                        Button(action: onAddFriend) {
                            Label("Add friends", systemImage: "person.badge.plus")
                                .font(.ui(15, .semibold))
                        }
                        .buttonStyle(.glassProminent)
                    }
                    .padding(.vertical, 4)
                }
                ForEach(sortedFriends) { friend in
                    NavigationLink(value: friend.id) {
                        FriendRow(friend: friend, status: status(for: friend), isNearby: proximity.nearbySince[friend.id] != nil)
                    }
                }
            } header: {
                Text("Friends")
            } footer: {
                if let error = friends.locationError {
                    Text(error)
                } else if let paused = pausedMessage {
                    Text(paused)
                }
            }
            .listRowBackground(Color.ypSurface)
        }
        .yoopaListStyle()
        .background(alignment: .topTrailing) {
            Circle()
                .fill(.ypPink)
                .opacity(0.14)
                .frame(width: 280, height: 280)
                .blur(radius: 80)
                .offset(x: 90, y: -110)
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        .navigationTitle("Friends")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Add friends", systemImage: "person.badge.plus", action: onAddFriend)
                    .buttonStyle(.glassProminent)
            }
        }
    }

    private var pausedMessage: String? {
        locations.isUploadingLocation ? nil : "Location sharing is paused (Ghost mode). Friends can't see you and hangouts won't start."
    }

    private var hangoutsThisMonth: Int {
        let start = Calendar.current.dateInterval(of: .month, for: .now)?.start ?? .distantPast
        return proximity.history.filter { $0.start >= start.timeIntervalSince1970 }.count + (proximity.hangout == nil ? 0 : 1)
    }

    /// Nearby first, then by distance, then by name.
    private var sortedFriends: [Friend] {
        let own = locations.latestLocation
        return friends.friends.sorted { a, b in
            let nearA = proximity.nearbySince[a.id] != nil, nearB = proximity.nearbySince[b.id] != nil
            if nearA != nearB { return nearA }
            let da = a.location?.distance(from: own) ?? .infinity, db = b.location?.distance(from: own) ?? .infinity
            if da != db { return da < db }
            return a.name < b.name
        }
    }

    private func status(for friend: Friend) -> FriendStatus {
        if let since = proximity.nearbySince[friend.id] { return .together(since: since) }
        guard let fix = friend.location else { return .unavailable }
        let age = Date.now.timeIntervalSince1970 - fix.updatedAt
        guard let meters = fix.distance(from: locations.latestLocation) else { return .noOwnLocation(updated: age) }
        return .away(meters: meters, updated: age)
    }
}

enum FriendStatus: Equatable {
    case together(since: Date)
    case away(meters: Double, updated: TimeInterval)
    case noOwnLocation(updated: TimeInterval)
    case unavailable

    func text(now: Date = .now) -> String {
        switch self {
        case let .together(since): "Together · \(Elapsed.short(since: since, now: now))"
        case let .away(meters, updated): "\(Self.distance(meters)) away · \(Self.age(updated))"
        case let .noOwnLocation(updated): "Shared location \(Self.age(updated))"
        case .unavailable: "Hasn't shared a location yet"
        }
    }

    static func distance(_ meters: Double) -> String {
        if meters < 1000 { return "\(Int(meters.rounded())) m" }
        return Measurement(value: meters / 1000, unit: UnitLength.kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(meters < 10_000 ? 1 : 0))))
    }

    static func age(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        if s < 15 { return "live" }
        if s < 60 { return "\(s)s ago" }
        if s < 3600 { return "\(s / 60)m ago" }
        if s < 86_400 { return "\(s / 3600)h ago" }
        return "\(s / 86_400)d ago"
    }
}

private struct FriendRow: View {
    let friend: Friend
    let status: FriendStatus
    let isNearby: Bool

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(initials: Initials.from(friend.name), size: 44, font: .ui(15, .semibold),
                       decoration: isNearby ? .ring(.ypTealText) : .none)
            VStack(alignment: .leading, spacing: 2) {
                Text(friend.name)
                    .font(.ui(16, .semibold))
                    .lineLimit(1)
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    Text(status.text(now: context.date))
                        .font(.ui(13))
                        .foregroundStyle(isNearby ? Color.ypTealText : .secondary)
                        .lineLimit(1)
                        .monospacedDigit()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if isNearby { StatusPill.live }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

private struct StatsRow: View {
    let friendCount: Int
    let nearbyCount: Int
    let hangoutsThisMonth: Int

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            StatTile(value: friendCount, label: friendCount == 1 ? "friend" : "friends", color: .ypOrange)
            StatTile(value: nearbyCount, label: "with you now", color: .ypTeal)
            StatTile(value: hangoutsThisMonth, label: hangoutsThisMonth == 1 ? "hangout this month" : "hangouts this month",
                     color: .ypPink)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct StatTile: View {
    let value: Int
    let label: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("\(value)")
                    .font(.unbounded(24))
                    .foregroundStyle(.ypText)
                    .contentTransition(.numericText())
                Spacer()
                Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
            }
            Text(label)
                .font(.ui(12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: YoopaRadius.statTile)
                .fill(.ypSurface)
                .overlay(alignment: .bottom) {
                    Capsule().fill(color.opacity(0.7)).frame(height: 3).padding(.horizontal, 12)
                }
                .clipShape(RoundedRectangle(cornerRadius: YoopaRadius.statTile))
        }
        .accessibilityElement(children: .combine)
    }
}

struct LiveHangoutRow: View {
    let card: HangoutCard

    var body: some View {
        HStack(spacing: 12) {
            GlassGlow(RoundedRectangle(cornerRadius: YoopaRadius.iconTile), size: CGSize(width: 44, height: 44),
                      layout: .rowTile(card.colors))
            VStack(alignment: .leading, spacing: 2) {
                Text(card.name)
                    .font(.ui(15, .semibold))
                    .lineLimit(1)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text("Together \(Elapsed.clock(since: card.since, now: context.date)) · \(card.lockStatus)")
                        .font(.ui(13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .monospacedDigit()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            StatusPill.live
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the hangout")
    }
}

// MARK: - Friend detail

struct FriendDetailScreen: View {
    let friends: FriendsManager
    let locations: LocationUploadManager
    let proximity: ProximityMonitor
    let uid: String
    let friendID: String
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingRemoval = false
    @State private var isRemoving = false
    @State private var removalError: String?
    @State private var photoURL: URL?

    private var friend: Friend? { friends.friends.first { $0.id == friendID } }

    var body: some View {
        List {
            if let friend {
                Section {
                    VStack(spacing: 10) {
                        ProfilePhoto(url: photoURL, initials: Initials.from(friend.name), size: 88)
                        Text(friend.name)
                            .font(.unbounded(22))
                            .multilineTextAlignment(.center)
                        if let since = proximity.nearbySince[friend.id] {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                Label("Together for \(Elapsed.clock(since: since, now: context.date))",
                                      systemImage: "person.2.fill")
                                    .font(.ui(14, .semibold))
                                    .foregroundStyle(.ypTealText)
                                    .monospacedDigit()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                if let location = friend.location {
                    Section {
                        Map(initialPosition: .region(MKCoordinateRegion(
                            center: CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude),
                            latitudinalMeters: 600, longitudinalMeters: 600))) {
                            Annotation(Initials.firstName(friend.name),
                                       coordinate: CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude),
                                       anchor: .bottom) {
                                PersonPin(name: friend.name)
                            }
                            UserAnnotation()
                        }
                        .mapStyle(.standard(pointsOfInterest: .excludingAll))
                        .frame(height: 220)
                        .listRowInsets(EdgeInsets())
                        .allowsHitTesting(false)
                    }
                    Section("Location") {
                        if let meters = location.distance(from: locations.latestLocation) {
                            LabeledContent("Distance", value: FriendStatus.distance(meters))
                        }
                        LabeledContent("Accuracy", value: "±\(Int(location.accuracy.rounded())) m")
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            LabeledContent("Updated", value: FriendStatus.age(context.date.timeIntervalSince1970 - location.updatedAt))
                                .monospacedDigit()
                        }
                    }
                    .listRowBackground(Color.ypSurface)
                } else {
                    Section("Location") {
                        Text("\(Initials.firstName(friend.name)) hasn't shared a location yet.")
                            .foregroundStyle(.secondary)
                    }
                    .listRowBackground(Color.ypSurface)
                }

                Section {
                    Button("Remove friend", role: .destructive) { confirmingRemoval = true }
                        .disabled(isRemoving)
                } footer: {
                    if let removalError { Text(removalError) }
                }
                .listRowBackground(Color.ypSurface)
            } else {
                Text("This friendship is no longer available.").foregroundStyle(.secondary)
                    .onAppear { dismiss() }
            }
        }
        .yoopaListStyle()
        .task(id: friend?.id) {
            guard friend != nil else { photoURL = nil; return }
            photoURL = await friends.photoURL(for: friendID, uid: uid)
        }
        .navigationTitle(friend.map { Initials.firstName($0.name) } ?? "Friend")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Remove friend?", isPresented: $confirmingRemoval, presenting: friend) { friend in
            Button("Remove", role: .destructive) { remove(friend) }
            Button("Cancel", role: .cancel) {}
        } message: { friend in
            Text("You and \(friend.name) will stop seeing each other's location.")
        }
    }

    private func remove(_ friend: Friend) {
        isRemoving = true
        removalError = nil
        Task {
            defer { isRemoving = false }
            do {
                try await friends.remove(friend, uid: uid)
                dismiss()
            } catch {
                removalError = "Could not remove this friend. Try again."
            }
        }
    }
}

// MARK: - Add friends

/// Show your QR code, share your link, or paste a friend's link. Accepting makes you friends.
struct AddFriendSheet: View {
    let friends: FriendsManager
    let uid: String
    let name: String
    /// Hands a pasted invite to the app-wide acceptance flow.
    var onOpenInvite: (FriendInvite) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @State private var invite: FriendInvite?
    @State private var loadError: String?
    @State private var pasted = ""
    @State private var pasteError: String?
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    qrCard
                    if let invite, let url = URL(string: invite.link) {
                        HStack(spacing: 10) {
                            ShareLink(item: url, subject: Text("Add me on Yoopa"),
                                      message: Text("Add me on Yoopa so our phones go down when we hang out:")) {
                                Label("Share link", systemImage: "square.and.arrow.up")
                                    .font(.ui(15, .semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glassProminent)
                            Button {
                                UIPasteboard.general.string = invite.link
                                withAnimation { copied = true }
                            } label: {
                                Label(copied ? "Copied" : "Copy link", systemImage: copied ? "checkmark" : "doc.on.doc")
                                    .font(.ui(15, .semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)
                        }
                        .controlSize(.large)
                    }
                    pasteCard
                }
                .padding(.horizontal, YoopaLayout.horizontalPadding)
                .padding(.vertical, 12)
            }
            .background(.ypBackground)
            .navigationTitle("Add friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
            .task { await loadInvite() }
        }
        .tint(.ypOrange)
    }

    private var qrCard: some View {
        VStack(spacing: 14) {
            Group {
                if let invite, let image = Self.qrCode(invite.link) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(16)
                        .background(.white, in: .rect(cornerRadius: 20))
                        .accessibilityLabel("Your Yoopa invite QR code")
                } else if let loadError {
                    VStack(spacing: 10) {
                        Text(loadError).font(.ui(14)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("Try again") { Task { await loadInvite() } }
                            .buttonStyle(.glass)
                    }
                } else {
                    ProgressView()
                }
            }
            .frame(width: 240, height: 240)
            Text(name).font(.unbounded(20))
            Text("Friends scan this with their camera or open your link. They're added as soon as they accept. Anyone who accepts can see your location.")
                .font(.ui(13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .yoopaCard(cornerRadius: 28)
    }

    private var pasteCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Got a friend's link?")
                .font(.ui(15, .semibold))
            HStack(spacing: 8) {
                TextField("yoopa://friend/…", text: $pasted)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.ui(14))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Color.ypSurface3, in: .rect(cornerRadius: 12))
                    .submitLabel(.go)
                    .onSubmit(addPasted)
                Button("Add", action: addPasted)
                    .buttonStyle(.glassProminent)
                    .disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Button {
                pasted = UIPasteboard.general.string ?? ""
                addPasted()
            } label: {
                Label("Paste from clipboard", systemImage: "doc.on.clipboard")
                    .font(.ui(14, .medium))
            }
            if let pasteError {
                Text(pasteError).font(.ui(12)).foregroundStyle(.ypPinkText)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .yoopaCard(cornerRadius: 24)
    }

    private func addPasted() {
        guard let parsed = FriendInvite(text: pasted) else {
            pasteError = "That isn't a Yoopa invite link."
            return
        }
        guard parsed.owner != uid else {
            pasteError = FriendsError.ownInvite.errorDescription
            return
        }
        pasteError = nil
        pasted = ""
        dismiss()
        onOpenInvite(parsed)
    }

    private func loadInvite() async {
        loadError = nil
        do {
            invite = try await friends.reusableInvite(uid: uid)
        } catch is CancellationError {
        } catch {
            loadError = "Couldn't create your invite. Check your connection."
        }
    }

    static func qrCode(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}
