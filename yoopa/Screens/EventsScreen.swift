import SwiftUI

/// Events tab: communities you're going to or hosting.
struct EventsScreen: View {
    var body: some View {
        List {
            Section {
                // TODO: data — communities and events don't exist yet; these rows are design placeholders.
                ForEach(PlaceholderData.communities) { community in
                    CommunityRow(community: community)
                }
            } header: {
                Text("Communities")
            } footer: {
                Text("Events are coming soon. Community hangouts will lock apps the same way hanging out with friends does.")
            }
            .listRowBackground(Color.ypSurface)
        }
        .yoopaListStyle()
        .background(alignment: .topLeading) {
            Circle()
                .fill(.ypOrange)
                .opacity(0.12)
                .frame(width: 280, height: 280)
                .blur(radius: 80)
                .offset(x: -100, y: -110)
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        .navigationTitle("Events")
    }
}

private struct CommunityRow: View {
    let community: PlaceholderData.Community

    private var tint: Color { community.role == .going ? .ypOrangeText : .ypPinkText }
    private var accent: Color { community.role == .going ? .ypOrange : .ypPink }

    var body: some View {
        HStack(spacing: 12) {
            IconTile(systemName: community.systemImage, tint: tint, background: accent.opacity(0.14),
                     size: 48, cornerRadius: YoopaRadius.iconTile, iconSize: 20, outline: accent.opacity(0.35))
            VStack(alignment: .leading, spacing: 3) {
                Text(community.name)
                    .font(.ui(16, .semibold))
                    .lineLimit(1)
                Text(community.detail)
                    .font(.ui(13))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            StatusPill(title: community.role == .going ? "Going" : "Hosting", foreground: tint,
                       background: accent.opacity(0.16))
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Events") {
    NavigationStack { EventsScreen() }
        .preferredColorScheme(.dark)
}
