import ActivityKit
import WidgetKit
import SwiftUI

struct YoopaActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ProximityActivityAttributes.self) { context in
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "person.2.fill")
                    .font(.title3)
                details(for: context)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    details(for: context)
                }
            } compactLeading: {
                Image(systemName: "person.2.fill")
            } compactTrailing: {
                if context.isStale {
                    Text("—")
                } else if let start = context.state.togetherSince {
                    elapsed(from: start)
                        .font(.caption2.weight(.semibold))
                        .frame(width: 48, alignment: .trailing)
                } else {
                    Text("\(context.state.distanceMeters) m")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                }
            } minimal: {
                Image(systemName: "person.2.fill")
            }
        }
    }

    private func details(for context: ActivityViewContext<ProximityActivityAttributes>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(context.isStale ? "Location update delayed" : context.state.friendName)
                .font(.headline)
                .lineLimit(2)
            if !context.isStale {
                if let start = context.state.togetherSince {
                    Text("\(elapsed(from: start)) together")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("\(context.state.distanceMeters) m away")
                        .font(.subheadline)
                        .monospacedDigit()
                }
            }
        }
    }

    private func elapsed(from start: Date) -> Text {
        Text(.durationOffset(to: start), format: Duration.UnitsFormatStyle(
            allowedUnits: [.hours, .minutes, .seconds],
            width: .narrow,
            maximumUnitCount: 1,
            fractionalPart: .hide(rounded: .towardZero)
        ))
        .monospacedDigit()
    }
}
