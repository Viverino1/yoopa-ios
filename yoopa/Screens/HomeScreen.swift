import MapKit
import SwiftUI

/// Find My–style map: your friends and your live hangout, with system Liquid Glass map controls.
struct HomeScreen: View {
    let hangout: HangoutCard?
    let friends: [FriendPin]
    var events: [YoopaEvent] = []
    var presentEventIDs: Set<String> = []
    var hasOwnLocation = true
    var onInvite: () -> Void = {}
    var onOpenHangout: () -> Void = {}

    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)

    var body: some View {
        Map(position: $position) {
            ForEach(events) { event in
                let here = presentEventIDs.contains(event.id)
                MapCircle(center: event.coordinate, radius: event.radius)
                    .foregroundStyle((here ? Color.ypTeal : Color.ypOrange).opacity(0.18))
                    .stroke(here ? Color.ypTeal : Color.ypOrange, lineWidth: 2)
                Marker(event.name, systemImage: here ? "lock.fill" : "calendar", coordinate: event.coordinate)
                    .tint(here ? .ypTeal : .ypOrange)
            }
            UserAnnotation()
            ForEach(friends) { friend in
                Annotation(Initials.firstName(friend.name), coordinate: friend.coordinate, anchor: .bottom) {
                    PersonPin(name: friend.name)
                        .accessibilityLabel(friend.isNearby ? "\(Initials.firstName(friend.name)), nearby" : Initials.firstName(friend.name))
                }
            }
            if let hangout {
                Annotation(hangout.name, coordinate: hangout.coordinate, anchor: .bottom) {
                    Button(action: onOpenHangout) {
                        HangoutBubble(hangout: hangout)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(hangout.name), live hangout, \(hangout.people.count) people")
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
        .mapControls {
            MapUserLocationButton()
            MapCompass()
            MapPitchToggle()
        }
        .overlay(alignment: .topLeading) {
            Button { onInvite() } label: {
                Label("Add friends", systemImage: "person.badge.plus")
                    .font(.ui(15, .semibold))
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .padding(.leading, 16)
            .padding(.top, 8)
        }
        .overlay(alignment: .bottom) {
            if let hangout {
                Button(action: onOpenHangout) {
                    LiveHangoutRow(card: hangout)
                        .padding(14)
                        .glassEffect(.regular, in: .rect(cornerRadius: 24))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            } else if !hasOwnLocation {
                Label("Waiting for your location…", systemImage: "location.slash")
                    .font(.ui(14, .semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.bottom, 16)
            } else if friends.isEmpty {
                emptyState
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Text("No one on the map yet")
                .font(.ui(17, .semibold))
            Text("Add friends to see where they are. When one is within 50 m, your phones go down.")
                .font(.ui(14))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button { onInvite() } label: {
                Label("Add friends", systemImage: "person.badge.plus")
                    .font(.ui(15, .semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
        }
        .padding(20)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }
}

/// Grey Find My–style pin for a friend who isn't with you: color only appears when people are together.
struct PersonPin: View {
    let name: String

    var body: some View {
        VStack(spacing: -4) {
            AvatarView(initials: Initials.from(name), size: 44, font: .ui(15, .semibold),
                       decoration: .border(.white, width: 3))
                .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
            Triangle()
                .fill(.white)
                .frame(width: 14, height: 9)
                .shadow(color: .black.opacity(0.25), radius: 2, y: 2)
        }
        .accessibilityElement()
        .accessibilityAddTraits(.isImage)
    }
}

private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

/// GlassGlow capsule with overlapping member avatars and a frosted "Name · 42m" label.
struct HangoutBubble: View {
    let hangout: HangoutCard

    private var isDuo: Bool { hangout.people.count <= 2 }
    private var avatarSize: CGFloat { isDuo ? 36 : 40 }
    private var overlap: CGFloat { isDuo ? 8 : 10 }
    /// Up to three faces, then a "+N" chip.
    private var visible: [PersonChip] { Array(hangout.people.prefix(3)) }
    private var extra: Int { hangout.people.count - visible.count }

    private var bubbleSize: CGSize {
        if isDuo { return CGSize(width: 96, height: 56) }
        let slots = CGFloat(visible.count + (extra > 0 ? 1 : 0))
        return CGSize(width: 28 + avatarSize + (avatarSize - overlap) * (slots - 1), height: 68)
    }

    var body: some View {
        VStack(spacing: 6) {
            GlassGlow(Capsule(), size: bubbleSize,
                      layout: isDuo ? .duoBubble(hangout.colors) : .groupBubble(hangout.colors),
                      frost: .bubble)
                .overlay(alignment: .leading) {
                    HStack(spacing: -overlap) {
                        ForEach(visible) { person in
                            AvatarView(initials: person.initials, size: avatarSize,
                                       font: .ui(isDuo ? 12 : 13, .semibold),
                                       decoration: .border(.white))
                        }
                        if extra > 0 {
                            AvatarView(initials: "+\(extra)", size: avatarSize, font: .ui(13, .bold),
                                       background: .ypText, foreground: .ypBackground)
                        }
                    }
                    .padding(.leading, 14)
                }
                .shadow(color: hangout.colors.first?.opacity(0.45) ?? .clear, radius: 14, y: 4)

            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text("\(hangout.name) · \(Elapsed.clock(since: hangout.since, now: context.date))")
                    .monospacedDigit()
                    .font(.ui(12, .semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .glassEffect(.regular, in: .capsule)
            }
        }
    }
}

extension HangoutCard {
    static let previewCrew = HangoutCard(
        name: "Jordan, Priya +1",
        people: [PersonChip(id: "me", name: "You", isMe: true), PersonChip(id: "jm", name: "Jordan Miles"),
                 PersonChip(id: "pk", name: "Priya Kumar"), PersonChip(id: "sr", name: "Sam Reed")],
        departures: [.init(person: PersonChip(id: "jd", name: "Jordan Day"), leftAt: .now.addingTimeInterval(-120))],
        since: .now.addingTimeInterval(-42 * 60 - 18), latitude: 38.6290, longitude: -90.1965,
        colors: GlowLayout.groupColors, lockStatus: "all apps locked"
    )
    static let previewDuo = HangoutCard(
        name: "You & Maya",
        people: [PersonChip(id: "me", name: "You", isMe: true), PersonChip(id: "ma", name: "Maya Alvarez")],
        since: .now.addingTimeInterval(-18 * 60), latitude: 38.6235, longitude: -90.1900,
        colors: GlowLayout.duoColors, lockStatus: "all apps locked"
    )
}

#Preview("Map") {
    TabView {
        Tab("Map", systemImage: "map.fill") {
            HomeScreen(
                hangout: .previewCrew,
                friends: [FriendPin(id: "sk", name: "Sam King", latitude: 38.6300, longitude: -90.1885, isNearby: true)]
            )
        }
        Tab("Friends", systemImage: "person.2.fill") { Color.clear }
    }
    .tint(.ypOrange)
    .preferredColorScheme(.dark)
}

/// MapKit doesn't draw in static previews, so this shows the annotations on their own.
#Preview("Map annotations") {
    ZStack(alignment: .topLeading) {
        Color.ypMapBase
        HangoutBubble(hangout: .previewCrew).offset(x: 36, y: 140)
        HangoutBubble(hangout: .previewDuo).offset(x: 224, y: 300)
        PersonPin(name: "Sam King").offset(x: 292, y: 120)
    }
    .frame(width: 390, height: 460)
    .preferredColorScheme(.dark)
}
