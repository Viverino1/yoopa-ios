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
    var showsBackgroundIndicator = false
    var hasAlwaysLocation = false
    var onBackgroundIndicator: (Bool) -> Void = { _ in }
    var blockingBreak: BlockingBreak?
    var saveBlockingBreak: (BlockingBreak?) throws -> Void = { _ in }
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
                    Text(message ?? "Yoopa can alert you and lock apps when a friend is within 50 m.")
                }
                .listRowBackground(Color.ypSurface)

                Section("App blocking") {
                    NavigationLink {
                        BlockingBreakEditor(window: blockingBreak, onSave: saveBlockingBreak)
                    } label: {
                        LabeledContent("Daily break", value: blockingBreak.map {
                            let start = BlockingBreak.time(for: $0.start).formatted(date: .omitted, time: .shortened)
                            let end = BlockingBreak.time(for: $0.end).formatted(date: .omitted, time: .shortened)
                            return "\(start) – \(end)"
                        } ?? "Off")
                    }
                }
                .listRowBackground(Color.ypSurface)

                Section("Privacy") {
                    LabeledContent("Who sees me on the map", value: "Friends")
                    Toggle(isOn: Binding(get: { showsBackgroundIndicator }, set: onBackgroundIndicator)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Background location indicator")
                            Text(hasAlwaysLocation
                                 ? "Show the blue indicator while Yoopa tracks in the background."
                                 : "Choose Always location access to keep sharing in the background with the indicator off.")
                                .font(.ui(12))
                                .foregroundStyle(.secondary)
                        }
                    }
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

private struct BlockingBreakEditor: View {
    let onSave: (BlockingBreak?) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var enabled: Bool
    @State private var start: Date
    @State private var end: Date
    @State private var error: String?

    init(window: BlockingBreak?, onSave: @escaping (BlockingBreak?) throws -> Void) {
        self.onSave = onSave
        let hours = window ?? .defaultHours
        _enabled = State(initialValue: window != nil)
        _start = State(initialValue: BlockingBreak.time(for: hours.start))
        _end = State(initialValue: BlockingBreak.time(for: hours.end))
    }

    private var draft: BlockingBreak {
        BlockingBreak(start: BlockingBreak.minute(of: start), end: BlockingBreak.minute(of: end))
    }

    var body: some View {
        Form {
            Section {
                Toggle("Daily break", isOn: $enabled)
                if enabled {
                    DatePicker("Starts", selection: $start, displayedComponents: .hourAndMinute)
                    DatePicker("Ends", selection: $end, displayedComponents: .hourAndMinute)
                }
            } footer: {
                Text(enabled && !draft.isValid
                     ? "Choose a break of at least 15 minutes."
                     : "During this time, Yoopa keeps apps unlocked. Hangouts and event attendance still count.")
            }
            .listRowBackground(Color.ypSurface)
            if let error {
                Section {
                    Text(error).foregroundStyle(.ypPinkText)
                }
                .listRowBackground(Color.ypSurface)
            }
        }
        .scrollContentBackground(.hidden)
        .background(.ypBackground)
        .navigationTitle("Daily break")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    do {
                        try onSave(enabled ? draft : nil)
                        dismiss()
                    } catch {
                        self.error = "Couldn’t schedule the break. Check that Yoopa has Screen Time access and try again."
                    }
                }
                .disabled(enabled && !draft.isValid)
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
