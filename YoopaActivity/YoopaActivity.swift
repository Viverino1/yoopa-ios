import ActivityKit
import WidgetKit
import SwiftUI

struct YoopaActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ProximityActivityAttributes.self) { context in
            Label(title(for: context), systemImage: "person.2.fill")
                .font(.headline)
                .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.center) {
                    Label(title(for: context), systemImage: "person.2.fill")
                }
            } compactLeading: {
                Image(systemName: "person.2.fill")
            } compactTrailing: {
                Text(context.isStale ? "—" : "\(context.state.nearbyCount ?? 0)")
            } minimal: {
                Image(systemName: "person.2.fill")
            }
        }
    }

    private func title(for context: ActivityViewContext<ProximityActivityAttributes>) -> String {
        guard !context.isStale, let count = context.state.nearbyCount else {
            return "Location update delayed"
        }
        return count == 1 ? "1 friend nearby" : "\(count) friends nearby"
    }
}
