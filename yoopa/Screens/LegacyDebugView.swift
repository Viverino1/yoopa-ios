import FirebaseAuth
import SwiftUI

/// Diagnostics behind the Debug button in Settings: upload/pull timing, raw coordinates and per-friend distances.
struct LegacyDebugView: View {
    @Bindable var runtime: ProximityRuntime
    private var manager: LocationUploadManager { runtime.locations }
    private var friends: FriendsManager { runtime.friends }
    private var proximity: ProximityMonitor { runtime.proximity }
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let user = runtime.user {
                    Section("Account") {
                        LabeledContent("Name", value: user.displayName ?? "—")
                        LabeledContent("UID", value: user.uid)
                            .font(.footnote.monospaced())
                    }
                }
                Section {
                    Button(manager.isUploadingLocation ? "Pause location updates" : "Resume location updates") {
                        manager.updateLocationUploadPreference(!manager.isUploadingLocation)
                    }
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Last upload: \(age(manager.lastLocationUpload, now: context.date))")
                            Text("Last friend pull: \(age(friends.lastPulled, now: context.date))")
                        }
                        .monospacedDigit()
                    }
                    if !manager.locationUploadStatus.isEmpty {
                        Text(manager.locationUploadStatus)
                    }
                    if let error = friends.locationError {
                        Text(error)
                    }
                } header: {
                    Text("Firebase sync")
                } footer: {
                    Text("Each upload to locations/{uid} is followed by a pull of every friend's location.")
                }
                .font(.footnote)

                Section("Proximity") {
                    LabeledContent("Friends within 50 m", value: "\(proximity.nearbySince.count)")
                    LabeledContent("Apps locked", value: proximity.appsLocked ? "Yes" : "No")
                    LabeledContent("Screen Time", value: proximity.blockingAuthorized ? "Authorized" : "Off")
                    LabeledContent("Alerts", value: proximity.alertsEnabled ? "On" : "Off")
                    if let message = proximity.settingMessage {
                        Text(message).foregroundStyle(.secondary)
                    }
                    ForEach(friends.friends) { friend in
                        LabeledContent(friend.name) {
                            if let meters = friend.location?.distance(from: manager.latestLocation) {
                                Text("\(Int(meters.rounded())) m").monospacedDigit()
                            } else {
                                Text("—")
                            }
                        }
                    }
                }
                .font(.footnote)

                Section("Events") {
                    LabeledContent("Joined", value: "\(runtime.events.events.count)")
                    LabeledContent("At an event now", value: runtime.presence.presentIDs.isEmpty ? "No" : "Yes")
                    Text("Last event pull: \(age(runtime.events.lastPulled, now: .now))")
                    ForEach(runtime.events.events) { event in
                        LabeledContent(event.name) {
                            if let meters = event.distance(from: manager.latestLocation) {
                                Text("\(Int(meters.rounded())) m / \(Int(event.radius)) m\(event.isLive() ? "" : " · not live")")
                                    .monospacedDigit()
                            } else {
                                Text("—")
                            }
                        }
                    }
                }
                .font(.footnote)

#if DEBUG
                Section {
                    Button("Simulated friend 20 m away") {
                        friends.simulateFriend(near: manager.latestLocation, meters: 20)
                        Task { await runtime.pullToRefresh() }
                    }
                    .disabled(manager.latestLocation == nil)
                    Button("Move simulated friend 300 m away") {
                        friends.simulateFriend(near: manager.latestLocation, meters: 300)
                        Task { await runtime.pullToRefresh() }
                    }
                    .disabled(friends.simulated == nil)
                    Button("Remove simulated friend", role: .destructive) {
                        friends.simulateFriend(near: nil, meters: 0)
                        Task { await runtime.pullToRefresh() }
                    }
                    .disabled(friends.simulated == nil)
                } header: {
                    Text("Test hangout")
                } footer: {
                    Text("Debug builds only. Adds a fake friend so you can try alerts, the Live Activity and the Live screen alone.")
                }
#endif

                Section("This phone") {
                    Text(manager.locationDiagnostic)
                    Text(manager.coordinatesDiagnostic).monospaced()
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            }
            .navigationTitle("Debug")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done") { dismiss() }
            }
            .refreshable { await runtime.pullToRefresh() }
        }
    }

    private func age(_ date: Date?, now: Date) -> String {
        guard let date else { return "never" }
        return "\(max(0, Int(now.timeIntervalSince(date))))s ago"
    }
}
