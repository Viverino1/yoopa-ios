import SwiftUI

/// Profile: avatar with GlassGlow halo, stats, recent hangouts and sign out.
struct ProfileScreen: View {
    let name: String
    let handle: String
    let groupCount: Int
    var onSettings: () -> Void = {}
    var onSignOut: () -> Void = {}

    @State private var confirmingSignOut = false

    var body: some View {
        List {
            Section {
                identity
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }

            Section {
                stats
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }

            Section("Recent hangouts") {
                // TODO: data — hangout history isn't saved; these rows are placeholders.
                ForEach(PlaceholderData.recentHangouts) { hangout in
                    LabeledContent {
                        Text(hangout.duration)
                            .font(.ui(15, .semibold))
                            .foregroundStyle(.ypText)
                    } label: {
                        Text(hangout.name)
                        Text(hangout.detail)
                    }
                }
            }
            .listRowBackground(Color.ypSurface)

            Section {
                Button("Sign out", role: .destructive) { confirmingSignOut = true }
            }
            .listRowBackground(Color.ypSurface)
        }
        .yoopaListStyle()
        .navigationTitle("Profile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Permissions and settings", systemImage: "gearshape", action: onSettings)
            }
        }
        .confirmationDialog("Sign out of Yoopa?", isPresented: $confirmingSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive, action: onSignOut)
        } message: {
            Text("Your apps won't lock for your groups until you sign back in.")
        }
    }

    private var identity: some View {
        VStack(spacing: 10) {
            ZStack {
                GlassGlow(Circle(), size: CGSize(width: 104, height: 104), layout: .halo(), clipsGlow: false)
                AvatarView(initials: Initials.from(name), size: 92, font: .unbounded(28),
                           decoration: .ring(.white.opacity(0.9), width: 3))
            }
            .frame(width: 104, height: 104)
            .padding(.top, 8)
            .accessibilityHidden(true)
            VStack(spacing: 2) {
                Text(name)
                    .font(.unbounded(22))
                    .foregroundStyle(.ypText)
                    .accessibilityAddTraits(.isHeader)
                // TODO: data — the community count is a placeholder.
                Text("\(handle) · \(groupCount == 1 ? "1 group" : "\(groupCount) groups") · \(PlaceholderData.communityCount) communities")
                    .font(.ui(14))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var stats: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            // TODO: data — all four stats are placeholders; see PlaceholderData.
            GridRow {
                ProfileStat(label: "Hangouts", value: "\(PlaceholderData.totalHangouts)", color: .ypOrange)
                ProfileStat(label: "Hours phone-free", value: "\(PlaceholderData.hoursPhoneFree)h", color: .ypText)
            }
            GridRow {
                ProfileStat(label: "Events attended", value: "\(PlaceholderData.eventsAttended)", color: .ypTeal)
                ProfileStat(label: "Events organized", value: "\(PlaceholderData.eventsOrganized)", color: .ypPink)
            }
        }
    }
}

private struct ProfileStat: View {
    let label: String
    let value: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8).accessibilityHidden(true)
                Text(label)
                    .font(.ui(13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Text(value)
                .font(.unbounded(28))
                .foregroundStyle(.ypText)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .yoopaCard()
        .accessibilityElement(children: .combine)
    }
}

#Preview("Profile") {
    TabView {
        Tab("Profile", systemImage: "person.crop.circle.fill") {
            NavigationStack {
                ProfileScreen(name: "Adit", handle: "@adit", groupCount: 4)
            }
        }
        Tab("Map", systemImage: "map.fill") { Color.clear }
    }
    .tint(.ypOrange)
    .preferredColorScheme(.dark)
}
