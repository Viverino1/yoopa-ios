import SwiftUI

/// Groups tab: who's together right now, your stats, and your groups (duos included).
/// Rows push GroupDetailScreen through the enclosing NavigationStack using the group ID.
struct GroupsScreen: View {
    let groups: [GroupRowModel]
    let hangouts: [HangoutCard]
    var loadError: String?
    var onNew: () -> Void = {}
    var onOpenLive: (String) -> Void = { _ in }
    var onJoin: (String) -> Void = { _ in }

    var body: some View {
        List {
            Section {
                StatsRow()
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }

            Section {
                if hangouts.isEmpty {
                    Text("No one's together right now. A hangout starts when 2 or more people in a group are within 50 m.")
                        .font(.ui(14))
                        .foregroundStyle(.secondary)
                }
                ForEach(hangouts) { hangout in
                    Button { onOpenLive(hangout.id) } label: {
                        LiveHangoutRow(hangout: hangout)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Label("Live now", systemImage: "dot.radiowaves.left.and.right")
                    .foregroundStyle(.ypTealText)
            }
            .listRowBackground(Color.ypSurface)

            Section("Your groups") {
                if groups.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(loadError ?? "No groups yet. Create one with a few friends and Yoopa locks your apps when you're together.")
                            .font(.ui(14))
                            .foregroundStyle(.secondary)
                        Button(action: onNew) {
                            Label("New group", systemImage: "plus")
                                .font(.ui(15, .semibold))
                        }
                        .buttonStyle(.glassProminent)
                    }
                    .padding(.vertical, 4)
                }
                ForEach(groups) { group in
                    NavigationLink(value: group.id) {
                        GroupListRow(group: group, onOpenLive: onOpenLive, onJoin: { onJoin(group.id) })
                    }
                }
            }
            .listRowBackground(Color.ypSurface)
        }
        .yoopaListStyle()
        .background(alignment: .topTrailing) {
            // Energy in the corner: a soft pink glow behind the large title.
            Circle()
                .fill(.ypPink)
                .opacity(0.14)
                .frame(width: 280, height: 280)
                .blur(radius: 80)
                .offset(x: 90, y: -110)
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        .navigationTitle("Groups")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New group", systemImage: "plus", action: onNew)
                    .buttonStyle(.glassProminent)
            }
        }
    }
}

/// The three headline numbers from the design's home sheet.
private struct StatsRow: View {
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            // TODO: data — hangout history and events aren't tracked; see PlaceholderData.
            StatTile(value: PlaceholderData.hangoutsThisMonth, label: "hangouts this month", color: .ypOrange)
            StatTile(value: PlaceholderData.eventsAttending, label: "events you're attending", color: .ypTeal)
            StatTile(value: PlaceholderData.eventsHosting,
                     label: PlaceholderData.eventsHosting == 1 ? "event you're hosting" : "events you're hosting",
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
                    // A thin brand-color underline keeps the tiles lively without shouting.
                    Capsule().fill(color.opacity(0.7)).frame(height: 3).padding(.horizontal, 12)
                }
                .clipShape(RoundedRectangle(cornerRadius: YoopaRadius.statTile))
        }
        .accessibilityElement(children: .combine)
    }
}

struct LiveHangoutRow: View {
    let hangout: HangoutCard

    var body: some View {
        HStack(spacing: 12) {
            GlassGlow(RoundedRectangle(cornerRadius: YoopaRadius.iconTile), size: CGSize(width: 44, height: 44),
                      layout: .rowTile(hangout.colors))
            VStack(alignment: .leading, spacing: 2) {
                Text(hangout.name)
                    .font(.ui(15, .semibold))
                    .lineLimit(1)
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text("\(hangout.people.count) in · phones down \(Elapsed.minutes(since: hangout.since, now: context.date)) min")
                        .font(.ui(13))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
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

private struct GroupListRow: View {
    let group: GroupRowModel
    let onOpenLive: (String) -> Void
    let onJoin: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            GlassGlow(RoundedRectangle(cornerRadius: YoopaRadius.iconTile), size: CGSize(width: 48, height: 48),
                      layout: .groupTile(group.palette, variant: group.variant))
            VStack(alignment: .leading, spacing: 3) {
                Text(group.name)
                    .font(.ui(16, .semibold))
                    .lineLimit(1)
                Text(group.subtitle)
                    .font(.ui(13))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            switch group.state {
            case let .live(hangoutID):
                Button("Live") { onOpenLive(hangoutID) }
                    .buttonStyle(.glassProminent)
                    .tint(.ypTeal)
                    .controlSize(.small)
                    .accessibilityLabel("Live, open hangout")
            case .invited:
                Button("Join", action: onJoin)
                    .buttonStyle(.glass)
                    .controlSize(.small)
                    .accessibilityLabel("Join \(group.name)")
            case .idle:
                EmptyView()
            }
        }
        .padding(.vertical, 2)
    }
}

#Preview("Groups") {
    TabView {
        Tab("Groups", systemImage: "person.2.fill") {
            NavigationStack {
                GroupsScreen(groups: [
                    GroupRowModel(id: "1", name: "Sunday crew", subtitle: "4 people · together right now",
                                  palette: GlowLayout.groupColors, variant: 0, state: .live(hangoutID: "1")),
                    GroupRowModel(id: "2", name: "You & Maya", subtitle: "Duo · with Maya",
                                  palette: [.ypPink, .ypOrange], variant: 0, state: .idle),
                    GroupRowModel(id: "3", name: "Family", subtitle: "Invited by Mom · 5 people",
                                  palette: [.ypTeal, .ypOrange, .ypPink], variant: 1, state: .invited),
                    GroupRowModel(id: "4", name: "Dorm 3B", subtitle: "3 people · paused during Class",
                                  palette: [.ypOrange, .ypTeal], variant: 1, state: .idle)
                ], hangouts: [.previewCrew, .previewDuo])
            }
        }
        Tab("Map", systemImage: "map.fill") { Color.clear }
    }
    .tint(.ypOrange)
    .preferredColorScheme(.dark)
}
