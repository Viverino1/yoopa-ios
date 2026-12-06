import SwiftUI

struct GroupDraft {
    var name = ""
    var memberIDs: Set<String> = []
    var maxMembers = YoopaGroup.defaultMaxMembers
    var appNames: [String] = []
    var windows: [NoLockWindow] = []
}

/// New group sheet: name it, pick friends, agree on apps and a no-lock schedule.
struct NewGroupScreen: View {
    let friends: [Friend]
    /// Friend invite link for "Share link"; nil while it's being created.
    var inviteLink: URL?
    var onCancel: () -> Void = {}
    var onShowQR: () -> Void = {}
    var onCreate: (GroupDraft) async throws -> Void = { _ in }

    @State private var draft = GroupDraft()
    @State private var showsFriendPicker = false
    @State private var isCreating = false
    @State private var errorMessage: String?
    @FocusState private var nameFocused: Bool

    private var selectedFriends: [Friend] { friends.filter { draft.memberIDs.contains($0.id) } }
    private var canCreate: Bool {
        !draft.name.trimmingCharacters(in: .whitespaces).isEmpty && !draft.memberIDs.isEmpty && !isCreating
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    glowCard
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                Section {
                    inviteButtons
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                } header: {
                    Text("Invite in one tap")
                } footer: {
                    Text("Friends join with one tap. No account needed to accept.")
                }

                Section {
                    Stepper(value: $draft.maxMembers, in: max(2, draft.memberIDs.count + 1)...12) {
                        LabeledContent("Group size", value: "\(draft.maxMembers)")
                    }
                    NavigationLink {
                        AppNamesEditor(names: $draft.appNames)
                    } label: {
                        LabeledContent("Allowed apps",
                                       value: draft.appNames.isEmpty ? "None" : draft.appNames.joined(separator: ", "))
                    }
                    LabeledContent("Suggest when together", value: "Within 50 m")
                    NavigationLink {
                        NoLockScheduleEditor(windows: $draft.windows)
                    } label: {
                        LabeledContent("Never lock during",
                                       value: draft.windows.first.map { NoLockFormat.summary($0) } ?? "Not set")
                    }
                } footer: {
                    if let errorMessage {
                        Text(errorMessage).foregroundStyle(.ypPinkText)
                    }
                }
                .listRowBackground(Color.ypSurface)
            }
            .scrollContentBackground(.hidden)
            .background(.ypBackground)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("New group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel, action: onCancel)
                }
            }
            .safeAreaInset(edge: .bottom) {
                createButton
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }
        }
        .tint(.ypOrange)
        .sheet(isPresented: $showsFriendPicker) {
            FriendPickerSheet(friends: friends, limit: draft.maxMembers - 1, selection: $draft.memberIDs)
        }
    }

    private var glowCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Group name")
                    .font(.ui(13, .semibold))
                    .foregroundStyle(.ypOnGlass)
                TextField("Sunday crew", text: $draft.name)
                    .font(.ui(17, .semibold))
                    .foregroundStyle(.ypText)
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .padding(.horizontal, 14)
                    .frame(height: 46)
                    .background(Color(hex: "#0B0B0E", opacity: 0.55), in: RoundedRectangle(cornerRadius: YoopaRadius.iconTile))
                    .overlay(RoundedRectangle(cornerRadius: YoopaRadius.iconTile).strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                    .accessibilityLabel("Group name")
                    .onChange(of: draft.name) { _, name in
                        if name.count > YoopaGroup.maxNameLength { draft.name = String(name.prefix(YoopaGroup.maxNameLength)) }
                    }
            }
            HStack(spacing: 8) {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        AvatarView(initials: "You", size: 44, decoration: .border(.white))
                            .accessibilityLabel("You")
                        // Everyone you add starts invited (dashed) until they accept.
                        ForEach(selectedFriends) { friend in
                            AvatarView(initials: Initials.from(friend.name), size: 44, foreground: .ypOnGlass,
                                       decoration: .border(.white.opacity(0.5), dashed: true))
                                .accessibilityLabel("\(friend.name), invited")
                        }
                        Button("Add from friends", systemImage: "plus") { showsFriendPicker = true }
                            .labelStyle(.iconOnly)
                            .font(.system(size: 17, weight: .bold))
                            .buttonStyle(.glass)
                            .buttonBorderShape(.circle)
                            .controlSize(.large)
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                Text("1 in\n\(draft.memberIDs.count) invited")
                    .font(.ui(12))
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(.ypOnGlass)
                    .fixedSize()
            }
        }
        .padding(16)
        .background {
            GlassGlow(RoundedRectangle(cornerRadius: YoopaRadius.glowCard), layout: .newGroupCard(), frost: .card)
        }
    }

    private var inviteButtons: some View {
        HStack(spacing: 8) {
            if let inviteLink {
                ShareLink(item: inviteLink) {
                    InviteLabel(title: "Share link", systemImage: "link")
                }
                .buttonStyle(.glassProminent)
            } else {
                Button {} label: {
                    InviteLabel(title: "Share link", systemImage: "link")
                }
                .buttonStyle(.glassProminent)
                .disabled(true)
                .accessibilityLabel("Share link, preparing")
            }
            Button(action: onShowQR) {
                InviteLabel(title: "QR code", systemImage: "qrcode")
            }
            .buttonStyle(.glass)
            // TODO: data — there is no nearby (Bluetooth/AirDrop) invite flow yet.
            Button {} label: {
                InviteLabel(title: "Nearby", systemImage: "dot.radiowaves.left.and.right")
            }
            .buttonStyle(.glass)
            .disabled(true)
            .accessibilityLabel("Nearby, not available yet")
        }
        .buttonBorderShape(.roundedRectangle(radius: YoopaRadius.card))
    }

    private var createButton: some View {
        Button(action: create) {
            HStack(spacing: 12) {
                if isCreating {
                    ProgressView()
                } else {
                    Text("Create group").font(.ui(17, .bold))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.glassProminent)
        .controlSize(.large)
        .disabled(!canCreate)
        .accessibilityHint(canCreate ? "" : "Add a name and at least one friend")
    }

    private func create() {
        guard canCreate else { return }
        nameFocused = false
        errorMessage = nil
        isCreating = true
        Task {
            defer { isCreating = false }
            do {
                try await onCreate(draft)
            } catch {
                errorMessage = (error as? FriendsError)?.errorDescription ?? "Could not create the group. Try again."
            }
        }
    }
}

private struct InviteLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 20, weight: .semibold))
            Text(title)
                .font(.ui(13, .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 64)
    }
}

#Preview("New group") {
    NewGroupScreen(
        friends: [Friend(id: "jm", name: "Jordan Miles"), Friend(id: "pk", name: "Priya Kumar")],
        inviteLink: URL(string: "yoopa://friend/abc/0123456789abcdef0123456789abcdef")
    )
    .preferredColorScheme(.dark)
}
