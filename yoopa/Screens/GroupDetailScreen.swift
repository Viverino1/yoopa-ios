import FamilyControls
import SwiftUI

struct GroupDetailActions {
    var join: () async throws -> Void = {}
    var leave: () async throws -> Void = {}
    var invite: ([Friend]) async throws -> Void = { _ in }
    var proposeApp: (String) async throws -> Void = { _ in }
    var approve: (GroupApp) async throws -> Void = { _ in }
    var removeApp: (GroupApp) async throws -> Void = { _ in }
    var addWindow: (NoLockWindow) async throws -> Void = { _ in }
    var removeWindow: (NoLockWindow) async throws -> Void = { _ in }
    /// Saves this phone's apps for an agreed name. Returns false if the selection was rejected.
    var link: (GroupApp, FamilyActivitySelection) -> Bool = { _, _ in true }
    var linkedSelection: (GroupApp) -> FamilyActivitySelection? = { _ in nil }
}

/// Group settings: members, agreed apps (with per-phone linking) and the no-lock schedule.
struct GroupDetailScreen: View {
    let group: YoopaGroup
    let uid: String
    let friends: [Friend]
    var liveHangoutID: String?
    var actions = GroupDetailActions()
    var onOpenLive: (String) -> Void = { _ in }
    var onBack: () -> Void = {}

    @State private var isBusy = false
    @State private var errorMessage: String?
    @State private var newApp = ""
    @State private var showsFriendPicker = false
    @State private var pickedFriends: Set<String> = []
    @State private var confirmingLeave = false
    @State private var linkingApp: GroupApp?
    @State private var linkSelection = FamilyActivitySelection()
    @State private var showsAppPicker = false

    private var joined: Bool { group.isJoined(uid) }
    private var palette: GroupPalette { GroupPalette(id: group.id, isDuo: group.isDuo) }

    var body: some View {
        Form {
            heroSection
            if group.isInvited(uid) { inviteSection }
            membersSection
            appsSection
            scheduleSection
            Section {
                Button(joined ? "Leave group" : "Decline invite", role: .destructive) { confirmingLeave = true }
                    .disabled(isBusy)
            }
            .listRowBackground(Color.ypSurface)
        }
        .scrollContentBackground(.hidden)
        .background(.ypBackground)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(group.name)
        .navigationBarTitleDisplayMode(.inline)
        .tint(.ypOrange)
        .sheet(isPresented: $showsFriendPicker, onDismiss: inviteFriends) {
            FriendPickerSheet(friends: friends, existing: Set(group.memberIDs),
                              limit: max(0, group.capacity - group.memberIDs.count), selection: $pickedFriends)
        }
        .familyActivityPicker(title: linkingApp.map { "Pick \($0.name)" } ?? "Pick app",
                              headerText: "Choose the app on this phone that matches the name your group agreed on.",
                              isPresented: $showsAppPicker, selection: $linkSelection)
        .onChange(of: showsAppPicker) { _, showing in
            guard !showing, let app = linkingApp else { return }
            linkingApp = nil
            if !actions.link(app, linkSelection) {
                errorMessage = "Choose 1 to 5 individual apps for \(app.name)."
            }
        }
        .confirmationDialog(joined ? "Leave \(group.name)?" : "Decline the invite to \(group.name)?",
                            isPresented: $confirmingLeave, titleVisibility: .visible) {
            Button(joined ? "Leave group" : "Decline", role: .destructive) {
                perform {
                    try await actions.leave()
                    onBack()
                }
            }
        } message: {
            Text("Your apps won't lock for this group anymore.")
        }
        .alert("Group", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Sections

    private var heroSection: some View {
        Section {
            VStack(spacing: 12) {
                GlassGlow(RoundedRectangle(cornerRadius: 26), size: CGSize(width: 88, height: 88),
                          layout: .groupTile(palette.colors, variant: palette.variant))
                    .shadow(color: palette.colors.first?.opacity(0.4) ?? .clear, radius: 18, y: 6)
                Text("\(group.joinedIDs.count) joined · \(group.invitedIDs.count) invited · up to \(group.capacity)")
                    .font(.ui(14))
                    .foregroundStyle(.secondary)
                if let liveHangoutID {
                    Button { onOpenLive(liveHangoutID) } label: {
                        Label("Live now", systemImage: "dot.radiowaves.left.and.right")
                            .font(.ui(15, .semibold))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.ypTeal)
                } else if let window = group.windows.first(where: { $0.contains(.now) }) {
                    StatusPill(title: "Paused for \(window.label)", foreground: .ypOrangeText,
                               background: .ypOrange.opacity(0.16))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .listRowBackground(Color.clear)
        }
    }

    private var inviteSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                Text("\(Initials.firstName(group.name(of: group.owner))) invited you")
                    .font(.ui(17, .semibold))
                Text("Join to lock apps together when 2 or more of you are within 50 m.")
                    .font(.ui(14))
                    .foregroundStyle(.ypOnGlass)
                Button {
                    perform { try await actions.join() }
                } label: {
                    Text("Join group").font(.ui(16, .bold)).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(isBusy)
            }
            .padding(16)
            .background {
                GlassGlow(RoundedRectangle(cornerRadius: YoopaRadius.glowCard), layout: .newGroupCard(palette.colors), frost: .card)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    private var membersSection: some View {
        Section("Members") {
            ForEach(group.memberIDs, id: \.self) { memberID in
                let isJoined = group.isJoined(memberID)
                HStack(spacing: 12) {
                    AvatarView(initials: memberID == uid ? "You" : Initials.from(group.name(of: memberID)), size: 34,
                               font: .ui(12, .semibold), foreground: isJoined ? .ypText : .ypOnGlass,
                               decoration: isJoined ? .none : .border(.white.opacity(0.5), dashed: true))
                    Text(memberID == uid ? "You" : group.name(of: memberID))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if isJoined {
                        StatusPill(title: "Joined")
                    } else {
                        StatusPill(title: "Invited", foreground: .secondary, background: .ypSurface3)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if joined && group.memberIDs.count < group.capacity {
                Button {
                    pickedFriends = []
                    showsFriendPicker = true
                } label: {
                    Label("Add friends", systemImage: "person.badge.plus")
                }
                .disabled(isBusy)
            }
        }
        .listRowBackground(Color.ypSurface)
    }

    private var appsSection: some View {
        Section {
            if group.appList.isEmpty {
                LabeledContent("No allowed apps", value: "All apps lock")
            }
            ForEach(group.appList) { app in
                appRow(app)
                    .swipeActions {
                        if joined {
                            Button("Remove", role: .destructive) {
                                perform { try await actions.removeApp(app) }
                            }
                        }
                    }
            }
            if joined {
                HStack {
                    TextField("Suggest an app, e.g. Maps", text: $newApp)
                        .submitLabel(.done)
                        .onSubmit(proposeApp)
                    Button("Add", action: proposeApp)
                        .buttonStyle(.glassProminent)
                        .disabled(newApp.trimmingCharacters(in: .whitespaces).isEmpty || isBusy)
                }
            }
        } header: {
            Text("Allowed apps")
        } footer: {
            Text("An app stays open only once everyone who has joined agrees. Then pick it on this phone so Yoopa knows which app it is. Swipe to remove an app for everyone.")
        }
        .listRowBackground(Color.ypSurface)
    }

    private func appRow(_ app: GroupApp) -> some View {
        let agreedCount = group.joinedIDs.filter(app.isApproved(by:)).count
        let agreed = group.isAgreed(app)
        let linked = actions.linkedSelection(app) != nil
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name)
                Text(agreed ? (linked ? "Agreed · linked on this phone" : "Agreed · pick it on this phone")
                            : "\(agreedCount) of \(group.joinedIDs.count) agreed")
                    .font(.ui(13))
                    .foregroundStyle(agreed ? Color.ypTealText : Color.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if joined && !app.isApproved(by: uid) {
                Button("Agree") { perform { try await actions.approve(app) } }
                    .buttonStyle(.glassProminent)
                    .tint(.ypTeal)
                    .controlSize(.small)
                    .disabled(isBusy)
            } else if agreed {
                Button(linked ? "Change" : "Pick app") {
                    linkingApp = app
                    linkSelection = actions.linkedSelection(app) ?? FamilyActivitySelection()
                    showsAppPicker = true
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }
        }
    }

    private var scheduleSection: some View {
        Section {
            if group.windows.isEmpty {
                LabeledContent("No schedule", value: "Always locks")
            }
            ForEach(group.windows) { window in
                VStack(alignment: .leading, spacing: 2) {
                    Text(window.label)
                    Text("\(NoLockFormat.days(window.days)) · \(NoLockFormat.time(window.start))–\(NoLockFormat.time(window.end))")
                        .font(.ui(13))
                        .foregroundStyle(.secondary)
                }
                .swipeActions {
                    if joined {
                        Button("Remove", role: .destructive) {
                            perform { try await actions.removeWindow(window) }
                        }
                    }
                }
            }
            if joined {
                NavigationLink {
                    NoLockWindowForm { window in perform { try await actions.addWindow(window) } }
                } label: {
                    Label("Add a time", systemImage: "plus.circle.fill")
                }
            }
        } header: {
            Text("Never lock during")
        } footer: {
            Text("Apps stay unlocked for this group during these times.")
        }
        .listRowBackground(Color.ypSurface)
    }

    // MARK: Helpers

    private func proposeApp() {
        let name = newApp
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        newApp = ""
        perform { try await actions.proposeApp(name) }
    }

    private func inviteFriends() {
        let chosen = friends.filter { pickedFriends.contains($0.id) }
        pickedFriends = []
        guard !chosen.isEmpty else { return }
        perform { try await actions.invite(chosen) }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                try await operation()
            } catch {
                errorMessage = (error as? FriendsError)?.errorDescription ?? "Could not update the group. Try again."
            }
        }
    }
}

extension YoopaGroup {
    static let preview = YoopaGroup(
        id: "crew", name: "Sunday crew", owner: "jm", maxMembers: 6,
        members: ["me": GroupMember(name: "Adit", joined: true), "jm": GroupMember(name: "Jordan Miles", joined: true),
                  "pk": GroupMember(name: "Priya Kumar", joined: true), "sr": GroupMember(name: "Sam Reed", joined: false)],
        noLock: ["w1": NoLockWindow(label: "Class", days: 0b0111110, start: 540, end: 900)],
        apps: ["a1": GroupApp(name: "Maps", approvals: ["me": true, "jm": true, "pk": true]),
               "a2": GroupApp(name: "Spotify", approvals: ["jm": true])]
    )
}

#Preview("Group detail") {
    NavigationStack {
        GroupDetailScreen(group: .preview, uid: "me", friends: [], liveHangoutID: "crew")
    }
    .preferredColorScheme(.dark)
}
