import SwiftUI

/// One permission row. `isOn` is the real system status; `onToggle` requests access or opens Settings.
struct PermissionItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let systemImage: String
    let color: Color
    var iconColor: Color = .white
    let isOn: Bool
    let onToggle: (Bool) -> Void
}

/// Settings-style sheet with the permissions Yoopa uses today, privacy options and Debug.
struct PermissionsSheet: View {
    let items: [PermissionItem]
    var message: String?
    var ghostMode = false
    var onGhostMode: (Bool) -> Void = { _ in }
    var onDebug: () -> Void = {}
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(items) { item in
                        Toggle(isOn: Binding(get: { item.isOn }, set: { item.onToggle($0) })) {
                            Label {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                    Text(item.subtitle)
                                        .font(.ui(12))
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                IconTile(systemName: item.systemImage, tint: item.iconColor, background: item.color)
                            }
                        }
                    }
                } header: {
                    Text("Permissions")
                } footer: {
                    Text(message ?? "When a friend is within 50 m, Yoopa alerts you and locks your apps until you part ways.")
                }
                .listRowBackground(Color.ypSurface)

                Section("Privacy") {
                    LabeledContent("Who sees me on the map", value: "Friends")
                    Toggle(isOn: Binding(get: { ghostMode }, set: { onGhostMode($0) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Ghost mode")
                            Text("Stop sharing your location. Hangouts won't start.")
                                .font(.ui(12))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .listRowBackground(Color.ypSurface)

                Section {
                    Button(action: onDebug) {
                        Label("Debug", systemImage: "ladybug")
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityHint("Shows the original diagnostics screen")
                }
                .listRowBackground(Color.ypSurface)
            }
            .scrollContentBackground(.hidden)
            .background(.ypBackground)
            .tint(.ypTeal)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
    }
}

#Preview("Settings") {
    Group {
            PermissionsSheet(items: [
                PermissionItem(id: "st", title: "Screen Time", subtitle: "Locks apps during hangouts",
                               systemImage: "hourglass", color: .ypOrange, isOn: true, onToggle: { _ in }),
                PermissionItem(id: "loc", title: "Location", subtitle: "Always & Precise, finds friends within 50 m",
                               systemImage: "location.fill", color: .ypTeal, isOn: true, onToggle: { _ in }),
                PermissionItem(id: "n", title: "Notifications", subtitle: "Alerts when friends are nearby",
                               systemImage: "bell.badge.fill", color: .ypPink, isOn: false, onToggle: { _ in }),
                PermissionItem(id: "la", title: "Live Activities", subtitle: "Timer on your Lock Screen",
                               systemImage: "timer", color: .ypText, iconColor: .ypBackground, isOn: true, onToggle: { _ in })
            ])
        }
        .preferredColorScheme(.dark)
}
