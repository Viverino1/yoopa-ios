import SwiftUI

/// Profile: avatar with GlassGlow halo, stats from your saved hangouts, recent hangouts and sign out.
struct ProfileScreen: View {
    let name: String
    let handle: String
    var photoURL: URL?
    let friendCount: Int
    var history: [HangoutRecord] = []
    var uid: String?
    var friends: FriendsManager?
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

            if let uid, let friends {
                Section {
                    NavigationLink {
                        HangoutProfileSettings(uid: uid, friends: friends)
                    } label: {
                        Label("Age & hangout ideas", systemImage: "sparkles")
                    }
                }
                .listRowBackground(Color.ypSurface)
            }

            Section("Recent hangouts") {
                if history.isEmpty {
                    Text("Hangouts with friends show up here once you've been together for a minute or more.")
                        .font(.ui(14))
                        .foregroundStyle(.secondary)
                }
                ForEach(history.prefix(10)) { hangout in
                    LabeledContent {
                        Text(Elapsed.short(since: Date(timeIntervalSince1970: hangout.start),
                                           now: Date(timeIntervalSince1970: hangout.end)))
                            .font(.ui(15, .semibold))
                            .foregroundStyle(.ypText)
                    } label: {
                        Text(hangout.names.map { Initials.firstName($0) }.joined(separator: ", "))
                        Text(Date(timeIntervalSince1970: hangout.start).formatted(.relative(presentation: .named)))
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
            Text("Friends won't see you and your apps won't lock until you sign back in.")
        }
    }

    private var identity: some View {
        VStack(spacing: 10) {
            ZStack {
                GlassGlow(Circle(), size: CGSize(width: 104, height: 104), layout: .halo(), clipsGlow: false)
                ProfilePhoto(url: photoURL, initials: Initials.from(name), size: 92)
                    .overlay { Circle().stroke(.white.opacity(0.9), lineWidth: 3).padding(-1.5) }
            }
            .frame(width: 104, height: 104)
            .padding(.top, 8)
            .accessibilityHidden(true)
            VStack(spacing: 2) {
                Text(name)
                    .font(.unbounded(22))
                    .foregroundStyle(.ypText)
                    .accessibilityAddTraits(.isHeader)
                Text("\(handle) · \(friendCount == 1 ? "1 friend" : "\(friendCount) friends")")
                    .font(.ui(14))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var stats: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                ProfileStat(label: "Hangouts", value: "\(history.count)", color: .ypOrange)
                ProfileStat(label: "Hours phone-free", value: hours, color: .ypText)
            }
            GridRow {
                ProfileStat(label: "Friends", value: "\(friendCount)", color: .ypTeal)
                ProfileStat(label: "Longest hangout", value: longest, color: .ypPink)
            }
        }
    }
}

extension ProfileScreen {
    private var hours: String {
        let total = history.reduce(0) { $0 + $1.duration } / 3600
        if total == 0 { return "0h" }
        return total < 10 ? "\(total.formatted(.number.precision(.fractionLength(1))))h" : "\(Int(total))h"
    }

    private var longest: String {
        guard let max = history.map(\.duration).max() else { return "—" }
        return Elapsed.short(since: .now.addingTimeInterval(-max))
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
                ProfileScreen(name: "Adit", handle: "@adit", friendCount: 4)
            }
        }
        Tab("Map", systemImage: "map.fill") { Color.clear }
    }
    .tint(.ypOrange)
    .preferredColorScheme(.dark)
}
