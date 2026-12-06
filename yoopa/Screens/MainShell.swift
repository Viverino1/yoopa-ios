import ActivityKit
import CoreLocation
import FirebaseAuth
import GoogleSignIn
import SwiftUI
import UIKit
import UserNotifications

enum MainTab: Hashable {
    case map, groups, events, profile
}

private struct LiveRoute: Identifiable, Equatable {
    let id: String
}

/// Signed-in shell: native TabView (Liquid Glass tab bar), New group and Settings sheets, Live and Debug.
/// Converts runtime state into the plain display models the screens draw.
struct MainShell: View {
    @Bindable var runtime: ProximityRuntime
    let user: FirebaseAuth.User
    @Binding var pendingInvite: FriendInvite?

    @State private var tab: MainTab = .map
    @State private var groupsPath: [String] = []
    @State private var showsNewGroup = false
    @State private var liveRoute: LiveRoute?
    @State private var showsSettings = false
    @State private var showsDebug = false
    @State private var qrInvite: FriendInvite?
    @State private var inviteLink: URL?
    @State private var liveActivitiesEnabled = ActivityAuthorizationInfo().areActivitiesEnabled
    @Environment(\.scenePhase) private var scenePhase

    private var uid: String { user.uid }
    private var proximity: ProximityMonitor { runtime.proximity }
    private var groups: GroupsManager { runtime.groups }
    private var locations: LocationUploadManager { runtime.locations }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Map", systemImage: "map.fill", value: .map) {
                HomeScreen(
                    hangouts: hangoutCards,
                    friends: friendPins,
                    onInvite: { showsNewGroup = true },
                    onOpenHangout: { liveRoute = LiveRoute(id: $0.id) }
                )
            }

            Tab("Groups", systemImage: "person.2.fill", value: .groups) {
                NavigationStack(path: $groupsPath) {
                    GroupsScreen(
                        groups: groupRows,
                        hangouts: hangoutCards,
                        loadError: groups.loadError,
                        onNew: { showsNewGroup = true },
                        onOpenLive: { liveRoute = LiveRoute(id: $0) },
                        onJoin: { groupID in
                            guard let group = groups.groups.first(where: { $0.id == groupID }) else { return }
                            run { try await groups.join(group, uid: uid) }
                        }
                    )
                    .refreshable { await runtime.pullToRefresh() }
                    .navigationDestination(for: String.self) { groupID in
                        groupDetail(groupID)
                    }
                }
            }

            Tab("Events", systemImage: "calendar", value: .events) {
                NavigationStack {
                    EventsScreen()
                }
            }

            Tab("Profile", systemImage: "person.crop.circle.fill", value: .profile) {
                NavigationStack {
                    ProfileScreen(
                        name: user.displayName ?? "Yoopa",
                        handle: handle,
                        groupCount: groups.groups(joinedBy: uid).count,
                        onSettings: openSettingsSheet,
                        onSignOut: signOut
                    )
                }
            }
        }
        .tint(.ypOrange)
        .tabBarMinimizeBehavior(.onScrollDown)
        .sheet(isPresented: $showsNewGroup) { newGroup }
        .sheet(isPresented: $showsSettings) { settings }
        .fullScreenCover(item: $liveRoute) { route in live(route) }
        .modifier(FriendInviteAcceptance(manager: runtime.friends, uid: uid, pendingInvite: $pendingInvite))
        .alert("Groups", isPresented: Binding(
            get: { groups.actionError != nil },
            set: { if !$0 { groups.actionError = nil } }
        )) {
            Button("OK", role: .cancel) { groups.actionError = nil }
        } message: {
            Text(groups.actionError ?? "")
        }
        .onChange(of: scenePhase) {
            if scenePhase == .active { liveActivitiesEnabled = ActivityAuthorizationInfo().areActivitiesEnabled }
        }
    }

    // MARK: Group detail

    @ViewBuilder
    private func groupDetail(_ groupID: String) -> some View {
        if let group = groups.groups.first(where: { $0.id == groupID }) {
            GroupDetailScreen(
                group: group, uid: uid, friends: runtime.friends.friends,
                liveHangoutID: hangoutCards.first { $0.groupID == groupID }?.id,
                actions: detailActions(for: group),
                onOpenLive: { liveRoute = LiveRoute(id: $0) },
                onBack: { groupsPath.removeAll { $0 == groupID } }
            )
        } else {
            // Left or removed while open.
            Color.ypBackground
                .onAppear { groupsPath.removeAll { $0 == groupID } }
        }
    }

    private func detailActions(for group: YoopaGroup) -> GroupDetailActions {
        let groups = groups
        let proximity = proximity
        let uid = uid
        return GroupDetailActions(
            join: { try await groups.join(group, uid: uid) },
            leave: { try await groups.leave(group, uid: uid) },
            invite: { try await groups.invite($0, to: group, uid: uid) },
            proposeApp: { try await groups.proposeApp(named: $0, in: group, uid: uid) },
            approve: { try await groups.approve($0, in: group, uid: uid) },
            removeApp: { app in
                try await groups.remove(app, from: group, uid: uid)
                proximity.unlinkApp(groupID: group.id, appID: app.id)
            },
            addWindow: { try await groups.add($0, to: group, uid: uid) },
            removeWindow: { try await groups.remove($0, from: group, uid: uid) },
            link: { proximity.linkApp(groupID: group.id, appID: $0.id, selection: $1) },
            linkedSelection: { proximity.linkedSelection(groupID: group.id, appID: $0.id) }
        )
    }

    // MARK: Sheets and covers

    private var newGroup: some View {
        NewGroupScreen(
            friends: runtime.friends.friends,
            inviteLink: inviteLink,
            onCancel: { showsNewGroup = false },
            onShowQR: {
                run { qrInvite = try await runtime.friends.reusableInvite(uid: uid) }
            },
            onCreate: { draft in
                let chosen = runtime.friends.friends.filter { draft.memberIDs.contains($0.id) }
                try await groups.create(name: draft.name, friends: chosen, maxMembers: draft.maxMembers,
                                        appNames: draft.appNames, windows: draft.windows, uid: uid)
                showsNewGroup = false
                tab = .groups
            }
        )
        .task {
            // ShareLink needs the link up front, so reuse (or create) the friend invite on open.
            guard inviteLink == nil, let invite = try? await runtime.friends.reusableInvite(uid: uid) else { return }
            inviteLink = URL(string: invite.link)
        }
        .sheet(item: $qrInvite) { invite in
            InviteQRCodeView(invite: invite)
        }
    }

    private var settings: some View {
        PermissionsSheet(items: permissionItems, message: proximity.settingMessage, onDebug: { showsDebug = true })
            .sheet(isPresented: $showsDebug) {
                LegacyDebugView(runtime: runtime)
            }
    }

    @ViewBuilder
    private func live(_ route: LiveRoute) -> some View {
        if let card = hangoutCards.first(where: { $0.id == route.id }) {
            LiveHangoutScreen(hangout: card, onClose: { liveRoute = nil })
        } else {
            // The hangout ended while this was opening or open.
            Color.ypBackground
                .ignoresSafeArea()
                .onAppear { liveRoute = nil }
        }
    }

    // MARK: Permissions

    private func openSettingsSheet() {
        liveActivitiesEnabled = ActivityAuthorizationInfo().areActivitiesEnabled
        showsSettings = true
    }

    /// The permissions Yoopa uses today. Each switch shows the real status; turning one on asks for it
    /// (or opens Settings if it was denied). iOS doesn't let apps revoke access, so off opens Settings.
    private var permissionItems: [PermissionItem] {
        [
            PermissionItem(
                id: "screenTime", title: "Screen Time", subtitle: "Locks apps during hangouts",
                systemImage: "hourglass", color: .ypOrange, isOn: proximity.blockingAuthorized
            ) { on in
                if on { Task { await proximity.enableAppBlocking() } } else { openSystemSettings() }
            },
            PermissionItem(
                id: "location", title: "Location", subtitle: "Always & Precise, finds your group",
                systemImage: "location.fill", color: .ypTeal,
                isOn: locations.hasAlwaysLocation && locations.hasPreciseLocation
            ) { on in
                // requestAlwaysLocation asks when it can and opens Settings when access was denied.
                if on && !locations.hasAlwaysLocation { locations.requestAlwaysLocation() } else { openSystemSettings() }
            },
            PermissionItem(
                id: "notifications", title: "Notifications", subtitle: "Alerts when friends are nearby",
                systemImage: "bell.badge.fill", color: .ypPink, isOn: proximity.alertsEnabled
            ) { on in
                guard on else { return openSystemSettings() }
                Task {
                    let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                    if status == .denied { openSystemSettings() } else { await proximity.enableAlerts() }
                }
            },
            PermissionItem(
                id: "liveActivities", title: "Live Activities", subtitle: "Timer on your Lock Screen",
                systemImage: "timer", color: .ypText, iconColor: .ypBackground, isOn: liveActivitiesEnabled
            ) { _ in
                openSystemSettings()
            }
        ]
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: Display models

    private var hangoutCards: [HangoutCard] {
        (proximity.hangouts + groups.observedHangouts).map(card(for:))
    }

    private func card(for hangout: GroupHangout) -> HangoutCard {
        let group = groups.groups.first { $0.id == hangout.groupID }
        let palette = GroupPalette(id: hangout.groupID, isDuo: group?.isDuo ?? (hangout.memberIDs.count == 2))
        let chip = { (id: String) in PersonChip(id: id, name: hangout.memberNames[id] ?? "Friend", isMe: id == uid) }
        return HangoutCard(
            id: hangout.id, groupID: hangout.groupID, name: hangout.name,
            people: hangout.memberIDs.map(chip),
            departures: hangout.departures.map { HangoutCard.Departure(person: chip($0.key), leftAt: $0.value) },
            since: hangout.since, latitude: hangout.latitude, longitude: hangout.longitude,
            includesMe: hangout.includesMe, colors: palette.colors,
            lockStatus: hangout.includesMe ? lockStatus(for: group) : "together now"
        )
    }

    private func lockStatus(for group: YoopaGroup?) -> String {
        guard proximity.blockingAuthorized else { return "Screen Time is off" }
        if let window = group?.windows.first(where: { $0.contains(.now) }) { return "paused for \(window.label)" }
        let allowed = group?.agreedApps.count ?? 0
        return allowed == 0 ? "all apps locked" : "\(allowed) app\(allowed == 1 ? "" : "s") allowed"
    }

    /// Everyone with a location who isn't already drawn inside a hangout bubble.
    private var friendPins: [FriendPin] {
        let together = Set(hangoutCards.flatMap { $0.people.map(\.id) })
        let own = locations.latestLocation
        return runtime.friends.friends.compactMap { friend in
            guard !together.contains(friend.id), let fix = friend.location,
                  CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: fix.latitude, longitude: fix.longitude))
            else { return nil }
            return FriendPin(id: friend.id, name: friend.name, latitude: fix.latitude, longitude: fix.longitude,
                             isNearby: (fix.distance(from: own) ?? .infinity) < 500)
        }
    }

    private var groupRows: [GroupRowModel] {
        let cards = hangoutCards
        return groups.groups.map { group in
            let palette = GroupPalette(id: group.id, isDuo: group.isDuo)
            let mine = cards.first { $0.groupID == group.id && $0.includesMe }
            let others = cards.filter { $0.groupID == group.id && !$0.includesMe }
            let state: GroupRowModel.State
            if group.isInvited(uid) {
                state = .invited
            } else if let live = mine ?? others.first {
                state = .live(hangoutID: live.id)
            } else {
                state = .idle
            }
            return GroupRowModel(id: group.id, name: group.name,
                                 subtitle: subtitle(for: group, mine: mine, others: others),
                                 palette: palette.colors, variant: palette.variant, state: state)
        }
    }

    private func subtitle(for group: YoopaGroup, mine: HangoutCard?, others: [HangoutCard]) -> String {
        let count = group.memberIDs.count
        let size = group.isDuo ? "Duo" : "\(count) people"
        if group.isInvited(uid) {
            return "Invited by \(Initials.firstName(group.name(of: group.owner))) · \(size)"
        }
        if mine != nil { return "\(size) · together right now" }
        if let other = others.first { return "\(size) · \(other.people.count) together now" }
        if let window = group.windows.first(where: { $0.contains(.now) }) { return "\(size) · paused during \(window.label)" }
        if group.isDuo, let other = group.memberIDs.first(where: { $0 != uid }) {
            return "Duo · with \(Initials.firstName(group.name(of: other)))"
        }
        let invited = group.invitedIDs.count
        return invited > 0 ? "\(size) · \(invited) invited" : size
    }

    private var handle: String {
        let base = user.email?.split(separator: "@").first.map(String.init)
            ?? (user.displayName ?? "yoopa").replacingOccurrences(of: " ", with: "")
        return "@\(base.lowercased())"
    }

    // MARK: Actions

    private func signOut() {
        do {
            try Auth.auth().signOut()
            GIDSignIn.sharedInstance.signOut()
        } catch {
            runtime.accountError = error.localizedDescription
        }
    }

    private func run(_ operation: @escaping @MainActor () async throws -> Void) {
        Task {
            do {
                try await operation()
            } catch {
                groups.actionError = (error as? FriendsError)?.errorDescription ?? "Could not complete the request."
            }
        }
    }
}

/// Accepting a `yoopa://friend/…` invite, unchanged from FriendsSections but available on every screen.
private struct FriendInviteAcceptance: ViewModifier {
    let manager: FriendsManager
    let uid: String
    @Binding var pendingInvite: FriendInvite?
    @State private var invitePreview: InvitePreview?
    @State private var isBusy = false

    func body(content: Content) -> some View {
        content
            .task(id: pendingInvite) {
                invitePreview = nil
                guard let invite = pendingInvite else { return }
                do {
                    let preview = try await manager.preview(invite, uid: uid)
                    guard !Task.isCancelled, invite == pendingInvite else { return }
                    invitePreview = preview
                } catch {
                    guard !Task.isCancelled, invite == pendingInvite else { return }
                    pendingInvite = nil
                    manager.actionError = "This invite cannot be opened. It may have expired."
                }
            }
            .confirmationDialog("Accept friend invite?", isPresented: Binding(
                get: { invitePreview != nil }, set: { if !$0 { invitePreview = nil } }
            ), presenting: invitePreview) { preview in
                Button("Accept and share location") {
                    guard let invite = pendingInvite else { return }
                    pendingInvite = nil
                    perform { try await manager.accept(invite, ownerName: preview.ownerName, uid: uid) }
                }
                Button("Cancel", role: .cancel) { pendingInvite = nil }
            } message: { preview in
                Text("You and \(preview.ownerName) will be able to see each other’s latest location.")
            }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !isBusy else { return }
        isBusy = true
        Task {
            defer { isBusy = false }
            do { try await operation() }
            catch {
                guard Auth.auth().currentUser?.uid == uid else { return }
                manager.actionError = (error as? FriendsError)?.errorDescription ?? "Could not complete the request."
            }
        }
    }
}
