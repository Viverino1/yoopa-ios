import FirebaseAuth
import GoogleSignIn
import SwiftUI

/// The original single-Form UI, kept behind the Debug button in the permissions sidebar.
/// Deep links, alerts and foreground handling moved to ContentView, so they aren't repeated here.
/// "Choose apps to allow" is gone because allowed apps are now agreed per group.
struct LegacyDebugView: View {
    @Bindable var runtime: ProximityRuntime
    private var manager: LocationUploadManager { runtime.locations }
    private var user: FirebaseAuth.User? { runtime.user }
    private var friends: FriendsManager { runtime.friends }
    private var proximity: ProximityMonitor { runtime.proximity }
    @State private var qrInvite: FriendInvite?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    if let user {
                        HStack(spacing: 12) {
                            ProfilePhoto(url: user.photoURL, size: 48)
                            VStack(alignment: .leading) {
                                Text(user.displayName ?? "Yoopa account").font(.headline)
                                if let email = user.email {
                                    Text(email).font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    } else {
                        AuthenticationView()
                    }
                }
                if user != nil {
                    Section {
                        Button("Sign out", role: .destructive) {
                            do {
                                try Auth.auth().signOut()
                                GIDSignIn.sharedInstance.signOut()
                            } catch {
                                runtime.accountError = error.localizedDescription
                            }
                        }
                    }
                }
                if manager.accountID != nil {
                    Section {
                        Button(manager.isUploadingLocation ? "Pause location updates" : "Resume location updates") {
                            manager.updateLocationUploadPreference(!manager.isUploadingLocation)
                        }
                        if let lastUpload = manager.lastLocationUpload {
                            TimelineView(.periodic(from: lastUpload, by: 1)) { context in
                                let seconds = max(0, Int(context.date.timeIntervalSince(lastUpload)))
                                Text("Last uploaded \(seconds)s ago")
                                    .monospacedDigit()
                            }
                            .font(.footnote)
                        }
                        if !manager.locationUploadStatus.isEmpty {
                            Text(manager.locationUploadStatus).font(.footnote)
                        }
                    } header: {
                        Text("Firebase location")
                    } footer: {
                        Text("Your friends can see your most recent location, even when uploads are off.")
                    }
                }
                if let user, manager.accountID == user.uid {
                    Section {
                        if !proximity.blockingAuthorized {
                            Button("Enable app blocking") { Task { await proximity.enableAppBlocking() } }
                        }
                        if !proximity.alertsEnabled {
                            Button("Enable proximity alerts") { Task { await proximity.enableAlerts() } }
                        }
                        if proximity.usesBackgroundLocation && !manager.hasAlwaysLocation {
                            Button("Allow background location") { manager.requestAlwaysLocation() }
                        }
                        if let message = proximity.settingMessage {
                            Text(message).font(.footnote).foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("Proximity")
                    } footer: {
                        Text("Apps lock during group hangouts, except the apps your group agreed on. Always Location and Precise Location help proximity alerts work while your phone is locked.")
                    }
                    FriendsSections(manager: friends, locationManager: manager, proximity: proximity, uid: user.uid,
                                    pendingInvite: .constant(nil), qrInvite: $qrInvite)
                        .id(user.uid)
                }
                Section("Debug") {
                    Text(manager.locationDiagnostic)
                    Text(manager.coordinatesDiagnostic).monospaced()
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            }
            .navigationTitle("Debug")
            .toolbar {
                Button("Done") { dismiss() }
            }
            .sheet(item: $qrInvite) { invite in
                InviteQRCodeView(invite: invite)
            }
            .onChange(of: user?.uid) {
                qrInvite = nil
            }
            .refreshable { await runtime.pullToRefresh() }
        }
    }
}
