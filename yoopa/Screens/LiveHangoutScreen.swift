import SwiftUI

/// Live hangout: the timer orb, who's in or left, a conversation prompt and "Leave early".
struct LiveHangoutScreen: View {
    let hangout: HangoutCard
    var appsLocked = false
    var unlocked = false
    var onLeaveEarly: () -> Void = {}
    var onClose: () -> Void = {}

    @State private var confirmingLeave = false

    @State private var promptIndex = 0
    @State private var showsPrompt = true

    /// The banner and "Left" status come from people who moved away during this hangout.
    private var latestDeparture: HangoutCard.Departure? {
        hangout.departures.max { $0.leftAt < $1.leftAt }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        orb(now: context.date)
                    }
                    members
                    if let latestDeparture {
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            departureBanner(latestDeparture, now: context.date)
                        }
                    }
                    if showsPrompt { promptCard }
                    leaveEarly
                }
                .padding(.horizontal, YoopaLayout.horizontalPadding)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(.ypBackground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close, action: onClose)
                        .accessibilityLabel("Back to map")
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text(hangout.name)
                            .font(.ui(17, .semibold))
                            .lineLimit(1)
                        Text("Live · \(hangout.lockStatus)")
                            .font(.ui(12, .semibold))
                            .foregroundStyle(.ypTealText)
                            .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
            }
        }
        .tint(.ypOrange)
    }

    private func orb(now: Date) -> some View {
        GlassGlow(Circle(), size: CGSize(width: 250, height: 250), layout: .orb(hangout.colors), frost: .orb, clipsGlow: false)
            .overlay {
                VStack(spacing: 6) {
                    Text(Elapsed.clock(since: hangout.since, now: now))
                        .font(.unbounded(50))
                        .tracking(-1)
                        .monospacedDigit()
                        .foregroundStyle(.ypText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText())
                    Text(appsLocked ? "phones down together" : "together")
                        .font(.ui(14, .medium))
                        .foregroundStyle(.ypOnGlass)
                }
                .padding(24)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Together for \(Elapsed.short(since: hangout.since, now: now))")
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
    }

    private var members: some View {
        // Centered when everyone fits; scrolls when more friends are here.
        ViewThatFits(in: .horizontal) {
            memberRow
            ScrollView(.horizontal) { memberRow }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
        }
    }

    private var memberRow: some View {
        HStack(spacing: 18) {
            ForEach(hangout.people) { person in
                memberChip(person.initials, status: "In", left: false, name: person.isMe ? "You" : person.name)
            }
            ForEach(hangout.departures.sorted { $0.leftAt < $1.leftAt }, id: \.person.id) { departure in
                memberChip(departure.person.initials, status: "Left", left: true, name: departure.person.name)
            }
        }
        .padding(3)
    }

    private func memberChip(_ initials: String, status: String, left: Bool, name: String) -> some View {
        VStack(spacing: 6) {
            AvatarView(initials: initials, size: 48, font: .ui(14, .semibold),
                       background: left ? Color(hex: "#1A1A20") : .ypAvatar,
                       foreground: left ? .ypSecondaryText : .ypText,
                       decoration: .ring(left ? .ypPink : .ypTealText))
            Text(status)
                .font(.ui(12, left ? .semibold : .regular))
                .foregroundStyle(left ? Color.ypPinkText : Color.ypSecondaryText)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(left ? "left" : "in")")
    }

    private func departureBanner(_ departure: HangoutCard.Departure, now: Date) -> some View {
        let minutes = Elapsed.minutes(since: departure.leftAt, now: now)
        return Label {
            Text("\(departure.person.firstName) left · \(minutes == 0 ? "just now" : "\(minutes) min ago")")
                .font(.ui(14, .medium))
                .frame(maxWidth: .infinity, alignment: .leading)
        } icon: {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.ypPinkText)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .glassEffect(.regular.tint(.ypPink.opacity(0.25)), in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var promptCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Try this", systemImage: "sparkles")
                .font(.ui(13, .bold))
                .textCase(.uppercase)
                .foregroundStyle(.ypOrangeText)
                .accessibilityAddTraits(.isHeader)
            // TODO: data — no ChatGPT/OpenAI integration exists; prompts rotate from PlaceholderData.
            Text(PlaceholderData.prompts[promptIndex % PlaceholderData.prompts.count])
                .font(.ui(17, .medium))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
            HStack(spacing: 8) {
                Button {
                    withAnimation(.snappy) { promptIndex += 1 }
                } label: {
                    Text("Another idea")
                        .font(.ui(15, .semibold))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                Button {
                    withAnimation { showsPrompt = false }
                } label: {
                    Text("We're good")
                        .font(.ui(15, .semibold))
                        .foregroundStyle(.ypText)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
            .controlSize(.large)
        }
        .padding(16)
        .yoopaCard(cornerRadius: 24, stroke: 0.07)
    }

    private var leaveEarly: some View {
        VStack(spacing: 6) {
            if unlocked {
                Label("Your apps are unlocked until this hangout ends", systemImage: "lock.open.fill")
                    .font(.ui(14, .medium))
                    .foregroundStyle(.secondary)
            } else {
                Button { confirmingLeave = true } label: {
                    Text("Leave early").font(.ui(15, .semibold))
                }
                .buttonStyle(.glass)
                .tint(.ypPink)
                .controlSize(.large)
                .disabled(!appsLocked)
                Text(appsLocked ? "Unlocks your apps until everyone here parts ways. Calls still come through."
                     : "Turn on Screen Time in Settings to lock apps during hangouts.")
                    .font(.ui(12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .confirmationDialog("Unlock your apps early?", isPresented: $confirmingLeave, titleVisibility: .visible) {
            Button("Unlock apps", role: .destructive, action: onLeaveEarly)
            Button("Stay", role: .cancel) {}
        } message: {
            Text("Apps lock again the next time a friend is within 50 m.")
        }
    }
}

#Preview("Live") {
    LiveHangoutScreen(hangout: .previewCrew, appsLocked: true)
        .preferredColorScheme(.dark)
}
