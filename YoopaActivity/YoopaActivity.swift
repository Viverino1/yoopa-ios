import ActivityKit
import WidgetKit
import SwiftUI

struct YoopaActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ProximityActivityAttributes.self) { context in
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 8) {
                    Image(systemName: context.state.friendCount > 1 ? "person.3.fill" : "person.2.fill")
                        .font(.title3)
                        .foregroundStyle(.orange)
                    names(for: context)
                    Spacer(minLength: 0)
                    timer(from: context.state.togetherSince)
                        .font(.title2.weight(.semibold))
                        .lineLimit(1)
                }
                subtitle(for: context)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .activityBackgroundTint(Color.black.opacity(0.6))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            Image(systemName: context.state.friendCount > 1 ? "person.3.fill" : "person.2.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.orange)
                                .accessibilityHidden(true)
                            names(for: context)
                                .lineLimit(1)
                                .layoutPriority(1)
                            Spacer(minLength: 4)
                            timer(from: context.state.togetherSince)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .frame(width: 74, alignment: .trailing)
                        }
                        subtitle(for: context)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.colorScheme, .dark)
                }
            } compactLeading: {
                Image(systemName: "person.2.fill")
                    .foregroundStyle(.orange)
            } compactTrailing: {
                timer(from: context.state.togetherSince)
                    .font(.caption2.weight(.semibold))
                    .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: "person.2.fill")
                    .foregroundStyle(.orange)
            }
        }
    }

    private func names(for context: ActivityViewContext<ProximityActivityAttributes>) -> some View {
        Text(context.state.friendNames)
            .font(.headline)
            .foregroundStyle(.white)
            .lineLimit(2)
    }

    private func subtitle(for context: ActivityViewContext<ProximityActivityAttributes>) -> some View {
        Text(context.isStale ? "Location update delayed"
             : context.state.appsLocked ? "Apps locked until you part ways." : "Together")
            .font(.subheadline)
            .foregroundStyle(.white.opacity(0.72))
            .lineLimit(1)
            .minimumScaleFactor(0.75)
    }

    /// Counts up live on the Lock Screen without app updates.
    private func timer(from start: Date) -> some View {
        Text(timerInterval: start...Date.distantFuture, countsDown: false)
            .monospacedDigit()
            .foregroundStyle(.white)
            .multilineTextAlignment(.trailing)
    }
}
