import SwiftUI

// MARK: - Friend picker

/// Sheet for choosing friends to invite into a group.
struct FriendPickerSheet: View {
    let friends: [Friend]
    /// Already in the group; shown checked and locked.
    var existing: Set<String> = []
    let limit: Int
    @Binding var selection: Set<String>
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if friends.isEmpty {
                        Text("No friends yet. Share your invite link first.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(friends) { friend in
                        let locked = existing.contains(friend.id)
                        let selected = locked || selection.contains(friend.id)
                        Button {
                            if selection.contains(friend.id) {
                                selection.remove(friend.id)
                            } else if selection.count < limit {
                                selection.insert(friend.id)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                AvatarView(initials: Initials.from(friend.name), size: 36, font: .ui(12, .semibold))
                                Text(friend.name)
                                    .font(.ui(16))
                                    .foregroundStyle(.ypText)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(selected ? Color.ypTeal : Color.secondary)
                            }
                        }
                        .disabled(locked)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                } footer: {
                    Text(selection.count >= limit ? "This group is full. Raise the group size to add more." : "They join when they accept the invite.")
                }
                .listRowBackground(Color.ypSurface)
            }
            .yoopaListStyle()
            .navigationTitle("Add friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Allowed app names

/// Edits the app names a new group proposes to keep open. Pushed from New group.
struct AppNamesEditor: View {
    @Binding var names: [String]
    @State private var draft = ""

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField("App name, e.g. Maps", text: $draft)
                        .submitLabel(.done)
                        .onSubmit(add)
                    Button("Add", action: add)
                        .buttonStyle(.glassProminent)
                        .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: {
                Text("Everyone in the group has to agree before an app stays open. Each person then picks the matching app on their own phone.")
            }
            .listRowBackground(Color.ypSurface)

            Section {
                if names.isEmpty {
                    LabeledContent("No apps yet", value: "All apps lock")
                }
                ForEach(names, id: \.self) { name in
                    Text(name)
                }
                .onDelete { names.remove(atOffsets: $0) }
            }
            .listRowBackground(Color.ypSurface)
        }
        .scrollContentBackground(.hidden)
        .background(.ypBackground)
        .navigationTitle("Allowed apps")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func add() {
        let name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !names.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else { return }
        names.append(String(name.prefix(YoopaGroup.maxNameLength)))
        draft = ""
    }
}

// MARK: - No-lock schedule

/// The list of no-lock windows for a new group. Pushed from New group.
struct NoLockScheduleEditor: View {
    @Binding var windows: [NoLockWindow]

    var body: some View {
        Form {
            Section {
                if windows.isEmpty {
                    LabeledContent("No schedule", value: "Always locks")
                }
                ForEach(windows, id: \.self) { window in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(window.label)
                        Text("\(NoLockFormat.days(window.days)) · \(NoLockFormat.time(window.start))–\(NoLockFormat.time(window.end))")
                            .font(.ui(13))
                            .foregroundStyle(.secondary)
                    }
                }
                .onDelete { windows.remove(atOffsets: $0) }
                NavigationLink {
                    NoLockWindowForm { windows.append($0) }
                } label: {
                    Label("Add a time", systemImage: "plus.circle.fill")
                        .foregroundStyle(.ypOrangeText)
                }
            } footer: {
                Text("Apps stay unlocked for this group during these times, even when you're together.")
            }
            .listRowBackground(Color.ypSurface)
        }
        .scrollContentBackground(.hidden)
        .background(.ypBackground)
        .navigationTitle("Never lock during")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Builds one weekly window when the group's app lock is off. Saves and pops (or dismisses).
struct NoLockWindowForm: View {
    let onSave: (NoLockWindow) -> Void
    @State private var label = "Class"
    @State private var days = 0b0111110
    @State private var start = NoLockWindowForm.date(minutes: 9 * 60)
    @State private var end = NoLockWindowForm.date(minutes: 15 * 60)
    @Environment(\.dismiss) private var dismiss

    private static let letters = ["S", "M", "T", "W", "T", "F", "S"]
    private static let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    private var startMinutes: Int { Self.minutes(start) }
    private var endMinutes: Int { Self.minutes(end) }
    private var isValid: Bool {
        !label.trimmingCharacters(in: .whitespaces).isEmpty && days != 0 && startMinutes != endMinutes
    }

    var body: some View {
        Form {
            Section("Label") {
                TextField("Class", text: $label)
            }
            .listRowBackground(Color.ypSurface)

            Section("Days") {
                HStack(spacing: 6) {
                    ForEach(0..<7, id: \.self) { day in
                        let on = days & (1 << day) != 0
                        Button(Self.letters[day]) { days ^= 1 << day }
                            .font(.ui(14, .semibold))
                            .frame(maxWidth: .infinity)
                            .buttonStyle(DayButtonStyle(isOn: on))
                            .accessibilityLabel(Self.names[day])
                            .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
            }
            .listRowBackground(Color.ypSurface)

            Section {
                DatePicker("From", selection: $start, displayedComponents: .hourAndMinute)
                DatePicker("Until", selection: $end, displayedComponents: .hourAndMinute)
            } footer: {
                if endMinutes < startMinutes { Text("Ends the next day.") }
            }
            .listRowBackground(Color.ypSurface)
        }
        .scrollContentBackground(.hidden)
        .background(.ypBackground)
        .tint(.ypOrange)
        .navigationTitle("Add a time")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(role: .confirm) {
                    onSave(NoLockWindow(label: label.trimmingCharacters(in: .whitespaces), days: days,
                                        start: startMinutes, end: endMinutes))
                    dismiss()
                }
                .disabled(!isValid)
            }
        }
    }

    private static func date(minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
    }

    private static func minutes(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}

/// Day chips: prominent glass when selected, regular glass when not.
private struct DayButtonStyle: PrimitiveButtonStyle {
    let isOn: Bool

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        if isOn {
            Button(configuration).buttonStyle(.glassProminent).buttonBorderShape(.circle)
        } else {
            Button(configuration).buttonStyle(.glass).buttonBorderShape(.circle)
        }
    }
}
