import ActivityKit
import CoreLocation
import FirebaseAuth
import GoogleSignIn
import SwiftUI
import UIKit
import UserNotifications

enum MainTab: Hashable {
    case map, friends, events, profile
}

/// Signed-in shell: native TabView (Liquid Glass tab bar), Add friends and Settings sheets, Live and Debug.
/// Converts runtime state into the plain display models the screens draw.
struct MainShell: View {
    @Bindable var runtime: ProximityRuntime
    let user: FirebaseAuth.User
    @Binding var pendingInvite: FriendInvite?
    @Binding var pendingEventInvite: EventInvite?

    @State private var tab: MainTab = .map
    @State private var friendsPath: [String] = []
    @State private var eventsPath: [EventRoute] = []
    @State private var showsAddFriend = false
    @State private var showsCreateEvent = false
    @State private var showsLive = false
    @State private var showsSettings = false
    @State private var showsDebug = false
    @State private var liveActivitiesEnabled = ActivityAuthorizationInfo().areActivitiesEnabled
    @AppStorage("didOfferPermissions") private var didOfferPermissions = false
    @Environment(\.scenePhase) private var scenePhase

    private var uid: String { user.uid }
    private var proximity: ProximityMonitor { runtime.proximity }
    private var friends: FriendsManager { runtime.friends }
    private var locations: LocationUploadManager { runtime.locations }
    private var events: EventsManager { runtime.events }
    private var presence: EventPresence { runtime.presence }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Map", systemImage: "map.fill", value: .map) {
                HomeScreen(
                    hangout: hangoutCard,
                    friends: friendPins,
                    events: events.events.filter { !$0.isOver() },
                    presentEventIDs: presence.presentIDs,
                    hasOwnLocation: locations.latestLocation != nil || !locations.isUploadingLocation,
                    onInvite: { showsAddFriend = true },
                    onOpenHangout: { showsLive = true }
                )
            }

            Tab("Friends", systemImage: "person.2.fill", value: .friends) {
                NavigationStack(path: $friendsPath) {
                    FriendsScreen(
                        friends: friends, locations: locations, proximity: proximity, uid: uid,
                        onAddFriend: { showsAddFriend = true },
                        onOpenLive: { showsLive = true }
                    )
                    .refreshable { await runtime.pullToRefresh() }
                    .navigationDestination(for: String.self) { friendID in
                        FriendDetailScreen(friends: friends, locations: locations, proximity: proximity,
                                           uid: uid, friendID: friendID)
                    }
                }
            }
            .badge(proximity.nearbySince.count)

            Tab("Events", systemImage: "calendar", value: .events) {
                NavigationStack(path: $eventsPath) {
                    EventsScreen(events: events, presence: presence, locations: locations, uid: uid,
                                 onCreate: { showsCreateEvent = true })
                    .refreshable { await runtime.pullToRefresh() }
                    .navigationDestination(for: EventRoute.self) { route in
                        EventDetailScreen(events: events, presence: presence, locations: locations,
                                          uid: uid, eventID: route.id,
                                          appsLocked: proximity.shieldsOn)
                    }
                }
            }
            .badge(presence.presentIDs.count)

            Tab("Profile", systemImage: "person.crop.circle.fill", value: .profile) {
                NavigationStack {
                    ProfileScreen(
                        name: user.displayName ?? "Yoopa",
                        handle: handle,
                        photoURL: user.photoURL,
                        friendCount: friends.friends.count,
                        history: proximity.history,
                        uid: uid,
                        friends: friends,
                        onSettings: openSettingsSheet,
                        onSignOut: signOut
                    )
                }
            }
        }
        .tint(.ypOrange)
        .tabBarMinimizeBehavior(.onScrollDown)
        .sheet(isPresented: $showsAddFriend) {
            AddFriendSheet(friends: friends, uid: uid, name: user.displayName ?? "Yoopa",
                           onOpenInvite: { pendingInvite = $0 })
        }
        .sheet(isPresented: $showsCreateEvent) {
            CreateEventSheet(events: events, uid: uid, ownLocation: locations.latestLocation) { event in
                tab = .events
                eventsPath = [EventRoute(id: event.id)]
            }
        }
        .sheet(isPresented: $showsSettings) { settings }
        .fullScreenCover(isPresented: $showsLive) { live }
        .modifier(FriendInviteAcceptance(manager: friends, uid: uid, pendingInvite: $pendingInvite,
                                         onAccepted: { tab = .friends }))
        .modifier(EventInviteAcceptance(events: events, uid: uid, pendingInvite: $pendingEventInvite,
                                        onJoined: { id in
                                            tab = .events
                                            eventsPath = [EventRoute(id: id)]
                                        }))
        .onChange(of: scenePhase) {
            if scenePhase == .active { liveActivitiesEnabled = ActivityAuthorizationInfo().areActivitiesEnabled }
        }
        .onChange(of: proximity.hangout == nil) { _, ended in
            if ended { showsLive = false }
        }
        .task {
            // First sign-in: show the permissions the hangout loop needs.
            guard !didOfferPermissions else { return }
            didOfferPermissions = true
            try? await Task.sleep(for: .seconds(0.6))
            openSettingsSheet()
        }
    }

    // MARK: Sheets and covers

    private var settings: some View {
        PermissionsSheet(items: permissionItems, message: proximity.settingMessage,
                         ghostMode: !locations.isUploadingLocation,
                         onGhostMode: { locations.updateLocationUploadPreference(!$0) },
                         showsBackgroundIndicator: locations.showsBackgroundIndicator,
                         hasAlwaysLocation: locations.hasAlwaysLocation,
                         onBackgroundIndicator: locations.setBackgroundIndicator,
                         blockingBreak: proximity.blockingBreak,
                         saveBlockingBreak: proximity.saveBlockingBreak,
                         onDebug: { showsDebug = true })
            .sheet(isPresented: $showsDebug) {
                LegacyDebugView(runtime: runtime)
            }
    }

    @ViewBuilder
    private var live: some View {
        if let card = hangoutCard {
            LiveHangoutScreen(hangout: card, appsLocked: proximity.appsLocked,
                              unlocked: proximity.unlockedForCurrentHangout,
                              canRelock: proximity.canRelockHangout,
                              scheduledBreak: proximity.isBreakActive,
                              uid: uid,
                              location: locations.latestLocation,
                              loadAgeBands: { await friends.hangoutAgeBands(friendIDs: $0, uid: uid) },
                              onUnlock: { proximity.setHangoutUnlocked(true) },
                              onRelock: { proximity.setHangoutUnlocked(false) },
                              onClose: { showsLive = false })
        } else {
            // The hangout ended while this was opening.
            Color.ypBackground
                .ignoresSafeArea()
                .onAppear { showsLive = false }
        }
    }

    // MARK: Permissions

    private func openSettingsSheet() {
        liveActivitiesEnabled = ActivityAuthorizationInfo().areActivitiesEnabled
        showsSettings = true
    }

    /// The permissions Yoopa uses. Each switch shows the real status; turning one on asks for it
    /// (or opens Settings if it was denied). iOS doesn't let apps revoke access, so off opens Settings.
    private var permissionItems: [PermissionItem] {
        [
            PermissionItem(
                id: "screenTime", title: "Screen Time", subtitle: "Locks all apps with friends and at events",
                systemImage: "hourglass", color: .ypOrange, isOn: proximity.blockingAuthorized
            ) { on in
                if on { Task { await proximity.enableAppBlocking() } } else { openSystemSettings() }
            },
            PermissionItem(
                id: "location", title: "Location", subtitle: "Always & Precise, finds friends within 50 m",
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
                id: "liveActivities", title: "Live Activities", subtitle: "Who's with you and for how long",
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

    private var hangoutCard: HangoutCard? {
        proximity.hangout.map {
            HangoutCard(hangout: $0, locked: proximity.appsLocked, blockingAuthorized: proximity.blockingAuthorized)
        }
    }

    /// Everyone with a location who isn't already drawn inside the hangout bubble.
    private var friendPins: [FriendPin] {
        let together = Set(proximity.nearbySince.keys)
        let own = locations.latestLocation
        return friends.friends.compactMap { friend in
            guard !together.contains(friend.id), let fix = friend.location,
                  CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude: fix.latitude, longitude: fix.longitude))
            else { return nil }
            return FriendPin(id: friend.id, name: friend.name, latitude: fix.latitude, longitude: fix.longitude,
                             isNearby: (fix.distance(from: own) ?? .infinity) < 500)
        }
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
}

/// Accepting a `yoopa://friend/…` invite (QR code, shared link or pasted link) from any screen.
private struct FriendInviteAcceptance: ViewModifier {
    let manager: FriendsManager
    let uid: String
    @Binding var pendingInvite: FriendInvite?
    var onAccepted: () -> Void = {}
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
                    if let error = error as? FriendsError, error == .ownInvite {
                        manager.actionError = error.errorDescription
                    } else if manager.friends.contains(where: { $0.id == invite.owner }) {
                        manager.actionError = FriendsError.alreadyFriends.errorDescription
                    } else {
                        manager.actionError = "This invite cannot be opened. It may have expired."
                    }
                }
            }
            .confirmationDialog("Add friend?", isPresented: Binding(
                get: { invitePreview != nil }, set: { if !$0 { invitePreview = nil } }
            ), presenting: invitePreview) { preview in
                Button("Add \(preview.ownerName)") {
                    guard let invite = pendingInvite else { return }
                    pendingInvite = nil
                    perform {
                        try await manager.accept(invite, ownerName: preview.ownerName, uid: uid)
                        onAccepted()
                    }
                }
                Button("Cancel", role: .cancel) { pendingInvite = nil }
            } message: { preview in
                Text("You and \(preview.ownerName) will see each other's location. When you're within 50 m, both your phones lock.")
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
