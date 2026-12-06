import ActivityKit
import WidgetKit
import SwiftUI

struct YoopaActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ProximityActivityAttributes.self) { context in
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: context.state.friendCount > 1 ? "person.3.fill" : "person.2.fill")
                    .font(.title3)
                    .foregroundStyle(.orange)
                details(for: context)
                Spacer(minLength: 0)
                timer(from: context.state.togetherSince)
                    .font(.title2.weight(.semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .activityBackgroundTint(Color.black.opacity(0.6))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "person.2.fill")
                        .font(.title2)
                        .foregroundStyle(.orange)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    timer(from: context.state.togetherSince)
                        .font(.title3.weight(.semibold))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    details(for: context)
                        .frame(maxWidth: .infinity, alignment: .leading)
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

    private func details(for context: ActivityViewContext<ProximityActivityAttributes>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(context.state.friendNames)
                .font(.headline)
                .lineLimit(2)
            Text(context.isStale ? "Location update delayed"
                 : context.state.appsLocked ? "Together · apps locked" : "Together")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    /// Counts up live on the Lock Screen without app updates.
    private func timer(from start: Date) -> some View {
        Text(timerInterval: start...Date.distantFuture, countsDown: false)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
    }
}
