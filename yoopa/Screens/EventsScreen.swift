import CoreLocation
import FirebaseAuth
import MapKit
import SwiftUI
import UIKit

struct EventRoute: Hashable {
    let id: String
}

/// Events tab: events you host or joined. While you're at one, your apps lock and your time is recorded.
struct EventsScreen: View {
    let events: EventsManager
    let presence: EventPresence
    let locations: LocationUploadManager
    let uid: String
    var onCreate: () -> Void = {}
    var onOpenInvite: (EventInvite) -> Void = { _ in }

    @State private var pasted = ""
    @State private var pasteError: String?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            List {
                let live = events.events.filter { $0.isLive(at: now) }
                let upcoming = events.events.filter { $0.start > now }
                let past = events.events.filter { $0.isOver(at: now) }.reversed()

                if !events.hasLoaded && events.events.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading events…").foregroundStyle(.secondary)
                    }
                    .listRowBackground(Color.ypSurface)
                } else if events.events.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("No events yet. Create one at a place and time, then invite people with a QR code or link. While you're there, everyone's apps lock and their time is recorded.")
                                .font(.ui(14))
                                .foregroundStyle(.secondary)
                            Button(action: onCreate) {
                                Label("Create event", systemImage: "plus")
                                    .font(.ui(15, .semibold))
                            }
                            .buttonStyle(.glassProminent)
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Color.ypSurface)
                }

                section("Happening now", live, tint: .ypTealText)
                section("Upcoming", upcoming)
                section("Past", Array(past))

                Section {
                    joinField
                } header: {
                    Text("Got an event link?")
                } footer: {
                    if let pasteError {
                        Text(pasteError).foregroundStyle(.ypPinkText)
                    } else if let error = events.loadError {
                        Text(error)
                    } else if !locations.isUploadingLocation {
                        Text("Location sharing is paused (Ghost mode). Events can't tell when you're there.")
                    }
                }
                .listRowBackground(Color.ypSurface)
            }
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
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Create event", systemImage: "plus", action: onCreate)
                    .buttonStyle(.glassProminent)
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [YoopaEvent], tint: Color = .secondary) -> some View {
        if !items.isEmpty {
            Section {
                ForEach(items) { event in
                    NavigationLink(value: EventRoute(id: event.id)) {
                        EventRow(event: event, visit: presence.visit(event.id),
                                 distance: event.distance(from: locations.latestLocation), uid: uid)
                    }
                }
            } header: {
                Text(title).foregroundStyle(tint)
            }
            .listRowBackground(Color.ypSurface)
        }
    }

    private var joinField: some View {
        HStack(spacing: 8) {
            TextField("yoopa://event/…", text: $pasted)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.ui(14))
                .submitLabel(.join)
                .onSubmit(joinPasted)
            Button("Paste", systemImage: "doc.on.clipboard") {
                pasted = UIPasteboard.general.string ?? ""
                joinPasted()
            }
            .labelStyle(.iconOnly)
            Button("Join", action: joinPasted)
                .buttonStyle(.glassProminent)
                .disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func joinPasted() {
        guard let invite = EventInvite(text: pasted) else {
            pasteError = "That isn't a Yoopa event link."
            return
        }
        pasteError = nil
        pasted = ""
        onOpenInvite(invite)
    }
}

private struct EventRow: View {
    let event: YoopaEvent
    let visit: EventPresence.Visit?
    let distance: Double?
    let uid: String

    var body: some View {
        HStack(spacing: 12) {
            IconTile(systemName: here ? "lock.fill" : "mappin.and.ellipse", tint: tint, background: accent.opacity(0.14),
                     size: 48, cornerRadius: YoopaRadius.iconTile, iconSize: 20, outline: accent.opacity(0.35))
            VStack(alignment: .leading, spacing: 3) {
                Text(event.name)
                    .font(.ui(16, .semibold))
                    .lineLimit(1)
                Text(event.timeText)
                    .font(.ui(13))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(detail(now: context.date))
                        .font(.ui(13))
                        .foregroundStyle(here ? .ypTealText : .secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if event.owner == uid {
                StatusPill(title: "Hosting", foreground: .ypPinkText, background: Color.ypPink.opacity(0.16))
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var here: Bool { visit?.currentStart != nil }
    private var tint: Color { here ? .ypTealText : .ypOrangeText }
    private var accent: Color { here ? .ypTeal : .ypOrange }

    private func detail(now: Date) -> String {
        let total = visit?.total(now: now) ?? 0
        if here { return "You're here · \(EventPresence.duration(total))" }
        if event.isOver(at: now) { return total > 0 ? "Attended · \(EventPresence.duration(total))" : "Missed" }
        var parts: [String] = []
        if let distance { parts.append("\(FriendStatus.distance(distance)) away") }
        if total > 0 { parts.append("\(EventPresence.duration(total)) so far") }
        if event.start > now { parts.append("starts \(event.start.formatted(.relative(presentation: .named)))") }
        return parts.isEmpty ? "Within \(Int(event.radius)) m counts as there" : parts.joined(separator: " · ")
    }
}

// MARK: - Detail

struct EventDetailScreen: View {
    let events: EventsManager
    let presence: EventPresence
    let locations: LocationUploadManager
    let uid: String
    let eventID: String
    var appsLocked = false
    @Environment(\.dismiss) private var dismiss
    @State private var showsInvite = false
    @State private var confirmingLeave = false
    @State private var isLeaving = false
    @State private var leaveError: String?

    private var event: YoopaEvent? { events.event(eventID) }

    var body: some View {
        List {
            if let event {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    header(event, now: context.date)
                }
                .listRowBackground(Color.clear)

                Section {
                    Map(initialPosition: .region(MKCoordinateRegion(center: event.coordinate,
                                                                    latitudinalMeters: max(300, event.radius * 4),
                                                                    longitudinalMeters: max(300, event.radius * 4)))) {
                        MapCircle(center: event.coordinate, radius: event.radius)
                            .foregroundStyle(Color.ypOrange.opacity(0.22))
                            .stroke(Color.ypOrange, lineWidth: 2)
                        Marker(event.name, systemImage: "mappin", coordinate: event.coordinate)
                            .tint(.ypOrange)
                        UserAnnotation()
                    }
                    .mapStyle(.standard(pointsOfInterest: .excludingAll))
                    .frame(height: 220)
                    .listRowInsets(EdgeInsets())
                    .allowsHitTesting(false)
                }

                Section {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let visit = presence.visit(event.id)
                        LabeledContent("Your time here", value: EventPresence.duration(visit?.total(now: context.date) ?? 0))
                            .monospacedDigit()
                    }
                    if let meters = event.distance(from: locations.latestLocation) {
                        LabeledContent("Distance", value: meters <= event.radius ? "Inside" : FriendStatus.distance(meters))
                    }
                    LabeledContent("Counts as there", value: "Within \(Int(event.radius)) m")
                } header: {
                    Text("You")
                } footer: {
                    Text("While you're inside the circle during the event, your apps lock and your time is recorded. Leave and come back and it adds to your total.")
                }
                .listRowBackground(Color.ypSurface)

                Section("People") {
                    let people = events.attendees[event.id] ?? []
                    if people.isEmpty {
                        Text("Loading…").foregroundStyle(.secondary)
                    }
                    ForEach(people) { person in
                        AttendeeRow(person: person, isYou: person.id == uid,
                                    localSeconds: person.id == uid ? presence.visit(event.id) : nil)
                    }
                }
                .listRowBackground(Color.ypSurface)

                Section {
                    Button { showsInvite = true } label: {
                        Label("Invite people", systemImage: "qrcode")
                    }
                    .disabled(event.isOver())
                } footer: {
                    Text("Anyone with the QR code or link can join. People join only through an invite.")
                }
                .listRowBackground(Color.ypSurface)

                Section {
                    Button(event.owner == uid ? "Delete event" : "Leave event", role: .destructive) {
                        confirmingLeave = true
                    }
                    .disabled(isLeaving)
                } footer: {
                    if let leaveError { Text(leaveError) }
                }
                .listRowBackground(Color.ypSurface)
            } else {
                Text("This event is no longer available.").foregroundStyle(.secondary)
                    .onAppear { dismiss() }
            }
        }
        .yoopaListStyle()
        .navigationTitle(event?.name ?? "Event")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: eventID) {
            // Others' time updates every 30 s while they're there; keep the list fresh while it's open.
            while !Task.isCancelled {
                if let event { await events.loadAttendees(for: event, uid: uid) }
                try? await Task.sleep(for: .seconds(10))
            }
        }
        .sheet(isPresented: $showsInvite) {
            if let event { EventInviteSheet(event: event) }
        }
        .alert(event?.owner == uid ? "Delete event?" : "Leave event?", isPresented: $confirmingLeave, presenting: event) { event in
            Button(event.owner == uid ? "Delete" : "Leave", role: .destructive) { leave(event) }
            Button("Cancel", role: .cancel) {}
        } message: { event in
            Text(event.owner == uid ? "Everyone loses \(event.name), including the time recorded there. This can't be undone."
                 : "Your apps won't lock at \(event.name) anymore. You'll need a new invite to rejoin.")
        }
    }

    private func header(_ event: YoopaEvent, now: Date) -> some View {
        let here = presence.visit(event.id)?.currentStart != nil
        return VStack(spacing: 8) {
            Text(event.name)
                .font(.unbounded(22))
                .multilineTextAlignment(.center)
            Text(event.timeText)
                .font(.ui(14))
                .foregroundStyle(.secondary)
            Text(event.owner == uid ? "You're hosting" : "Hosted by \(event.ownerName)")
                .font(.ui(13))
                .foregroundStyle(.secondary)
            Group {
                if here {
                    StatusPill(title: appsLocked ? "You're here · apps locked" : "You're here", foreground: .ypTealText, background: Color.ypTeal.opacity(0.16))
                } else if event.isLive(at: now) {
                    StatusPill(title: "Happening now", foreground: .ypOrangeText, background: Color.ypOrange.opacity(0.16))
                } else if event.start > now {
                    StatusPill(title: "Starts \(event.start.formatted(.relative(presentation: .named)))",
                               foreground: .ypOrangeText, background: Color.ypOrange.opacity(0.16))
                } else {
                    StatusPill(title: "Ended", foreground: .secondary, background: Color.ypSurface3)
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }

    private func leave(_ event: YoopaEvent) {
        isLeaving = true
        leaveError = nil
        Task {
            defer { isLeaving = false }
            do {
                try await events.leave(event, uid: uid)
                dismiss()
            } catch {
                leaveError = event.owner == uid ? "Could not delete this event. Try again." : "Could not leave this event. Try again."
            }
        }
    }
}

private struct AttendeeRow: View {
    let person: EventAttendee
    let isYou: Bool
    /// Your own time comes from this phone, which is ahead of the last upload.
    let localSeconds: EventPresence.Visit?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let seconds = localSeconds?.total(now: context.date) ?? person.seconds
            let present = localSeconds.map { $0.currentStart != nil } ?? (person.present && context.date.timeIntervalSince1970 * 1000 - person.updatedAt < 120_000)
            HStack(spacing: 12) {
                AvatarView(initials: Initials.from(person.name), size: 36, font: .ui(13, .semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text(isYou ? "\(person.name) (you)" : person.name)
                        .font(.ui(15, .medium))
                        .lineLimit(1)
                    Text(present ? "Here now" : seconds > 0 ? "Attended" : (person.joined ? "Not here yet" : "Left the event"))
                        .font(.ui(12))
                        .foregroundStyle(present ? .ypTealText : .secondary)
                }
                Spacer()
                Text(seconds > 0 ? EventPresence.duration(seconds) : "—")
                    .font(.ui(15, .semibold))
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Invite

struct EventInviteSheet: View {
    let event: YoopaEvent
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    VStack(spacing: 14) {
                        if let image = AddFriendSheet.qrCode(event.invite.link) {
                            Image(uiImage: image)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .padding(16)
                                .background(.white, in: .rect(cornerRadius: 20))
                                .frame(width: 240, height: 240)
                                .accessibilityLabel("QR code to join \(event.name)")
                        }
                        Text(event.name).font(.unbounded(20)).multilineTextAlignment(.center)
                        Text(event.timeText).font(.ui(14)).foregroundStyle(.secondary)
                        Text("People scan this with their camera or open the link to join. While they're there, their apps lock and their time is recorded.")
                            .font(.ui(13))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity)
                    .yoopaCard(cornerRadius: 28)

                    if let url = URL(string: event.invite.link) {
                        HStack(spacing: 10) {
                            ShareLink(item: url, subject: Text(event.name),
                                      message: Text("Join \(event.name) on Yoopa (\(event.timeText)):")) {
                                Label("Share link", systemImage: "square.and.arrow.up")
                                    .font(.ui(15, .semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glassProminent)
                            Button {
                                UIPasteboard.general.string = event.invite.link
                                withAnimation { copied = true }
                            } label: {
                                Label(copied ? "Copied" : "Copy link", systemImage: copied ? "checkmark" : "doc.on.doc")
                                    .font(.ui(15, .semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.glass)
                        }
                        .controlSize(.large)
                    }
                }
                .padding(.horizontal, YoopaLayout.horizontalPadding)
                .padding(.vertical, 12)
            }
            .background(.ypBackground)
            .navigationTitle("Invite people")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
        }
        .tint(.ypOrange)
    }
}

// MARK: - Create

struct CreateEventSheet: View {
    let events: EventsManager
    let uid: String
    var onCreated: (YoopaEvent) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var center: CLLocationCoordinate2D
    @State private var position: MapCameraPosition
    @State private var radius: Double = 75
    @State private var start: Date
    @State private var end: Date
    @State private var isCreating = false
    @State private var error: String?
    private let ownLocation: CLLocation?

    init(events: EventsManager, uid: String, ownLocation: CLLocation?, onCreated: @escaping (YoopaEvent) -> Void = { _ in }) {
        self.events = events
        self.uid = uid
        self.ownLocation = ownLocation
        self.onCreated = onCreated
        let coordinate = ownLocation?.coordinate ?? CLLocationCoordinate2D(latitude: 38.9869, longitude: -76.9426)
        _center = State(initialValue: coordinate)
        _position = State(initialValue: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 500, longitudinalMeters: 500)))
        let now = Date.now
        _start = State(initialValue: now)
        _end = State(initialValue: now.addingTimeInterval(2 * 3600))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Event name", text: $name)
                        .font(.ui(16))
                        .submitLabel(.done)
                }
                .listRowBackground(Color.ypSurface)

                Section {
                    Map(position: $position) {
                        MapCircle(center: center, radius: radius)
                            .foregroundStyle(Color.ypOrange.opacity(0.22))
                            .stroke(Color.ypOrange, lineWidth: 2)
                        UserAnnotation()
                    }
                    .mapStyle(.standard(pointsOfInterest: .excludingAll))
                    .onMapCameraChange(frequency: .continuous) { context in
                        center = context.region.center
                    }
                    .overlay {
                        Image(systemName: "mappin")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(.ypOrange)
                            .shadow(radius: 3)
                            .offset(y: -14)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    .frame(height: 280)
                    .listRowInsets(EdgeInsets())

                    if let ownLocation {
                        Button {
                            withAnimation {
                                position = .region(MKCoordinateRegion(center: ownLocation.coordinate,
                                                                      latitudinalMeters: 500, longitudinalMeters: 500))
                            }
                        } label: {
                            Label("Use my location", systemImage: "location.fill")
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent("Radius", value: "\(Int(radius)) m")
                        Slider(value: $radius, in: 25...500, step: 5) {
                            Text("Radius")
                        }
                    }
                } header: {
                    Text("Place")
                } footer: {
                    Text("Move the map to put the pin on the spot. Anyone inside the circle while the event is on counts as there.")
                }
                .listRowBackground(Color.ypSurface)

                Section {
                    DatePicker("Starts", selection: $start)
                    DatePicker("Ends", selection: $end, in: start...)
                } header: {
                    Text("Time")
                } footer: {
                    if let error {
                        Text(error).foregroundStyle(.ypPinkText)
                    } else {
                        Text("Apps lock only between these times. Events can last up to 7 days.")
                    }
                }
                .listRowBackground(Color.ypSurface)
            }
            .scrollContentBackground(.hidden)
            .background(.ypBackground)
            .navigationTitle("New event")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: start) { _, newStart in
                if end <= newStart { end = newStart.addingTimeInterval(2 * 3600) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isCreating {
                        ProgressView()
                    } else {
                        Button("Create", role: .confirm, action: create)
                            .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .tint(.ypOrange)
        .interactiveDismissDisabled(isCreating)
    }

    private func create() {
        isCreating = true
        error = nil
        Task {
            defer { isCreating = false }
            do {
                let event = try await events.create(name: name, coordinate: center, radius: radius,
                                                    start: start, end: end, uid: uid)
                dismiss()
                onCreated(event)
            } catch let failure as EventsError {
                error = failure.errorDescription
            } catch {
                self.error = "Couldn't create the event. Check your connection and try again."
            }
        }
    }
}

// MARK: - Joining

/// Joining through a `yoopa://event/…` invite (QR code, shared link or pasted link) from any screen.
struct EventInviteAcceptance: ViewModifier {
    let events: EventsManager
    let uid: String
    @Binding var pendingInvite: EventInvite?
    var onJoined: (String) -> Void = { _ in }
    @State private var preview: EventInvitePreview?
    @State private var isBusy = false

    func body(content: Content) -> some View {
        content
            .task(id: pendingInvite) {
                preview = nil
                guard let invite = pendingInvite else { return }
                do {
                    let loaded = try await events.preview(invite, uid: uid)
                    guard !Task.isCancelled, invite == pendingInvite else { return }
                    preview = loaded
                } catch {
                    guard !Task.isCancelled, invite == pendingInvite else { return }
                    pendingInvite = nil
                    if let error = error as? EventsError {
                        events.actionError = error.errorDescription
                        if case .alreadyJoined = error { onJoined(invite.eventID) }
                    } else {
                        events.actionError = "This invite can't be opened. The event may have been deleted."
                    }
                }
            }
            .confirmationDialog("Join event?", isPresented: Binding(
                get: { preview != nil }, set: { if !$0 { preview = nil } }
            ), presenting: preview) { preview in
                Button("Join \(preview.eventName)") {
                    guard let invite = pendingInvite else { return }
                    pendingInvite = nil
                    guard !isBusy else { return }
                    isBusy = true
                    Task {
                        defer { isBusy = false }
                        do {
                            try await events.join(invite, uid: uid)
                            onJoined(invite.eventID)
                        } catch {
                            guard Auth.auth().currentUser?.uid == uid else { return }
                            events.actionError = (error as? LocalizedError)?.errorDescription ?? "Could not join the event."
                        }
                    }
                }
                Button("Cancel", role: .cancel) { pendingInvite = nil }
            } message: { preview in
                Text("Hosted by \(preview.ownerName), \(preview.start.formatted(date: .abbreviated, time: .shortened)). While you're there, your apps lock and your time is recorded.")
            }
            .alert("Events", isPresented: Binding(
                get: { events.actionError != nil }, set: { if !$0 { events.actionError = nil } }
            )) {
                Button("OK", role: .cancel) { events.actionError = nil }
            } message: {
                Text(events.actionError ?? "")
            }
    }
}

#Preview("Events") {
    NavigationStack {
        EventsScreen(events: EventsManager(), presence: EventPresence(), locations: LocationUploadManager(), uid: "me")
    }
    .preferredColorScheme(.dark)
}
