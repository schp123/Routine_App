import ActivityKit
import SwiftUI
import WidgetKit

struct RestLive: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RestAttributes.self) { c in
            RestLiveView(state: c.state, title: c.attributes.title, over: c.isStale || c.state.end <= .now)
                .activityBackgroundTint(T.ink).activitySystemActionForegroundColor(.white)
        } dynamicIsland: { c in
            let over = c.isStale || c.state.end <= .now
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) { RestLiveView(state: c.state, title: c.attributes.title, over: over) }
            } compactLeading: {
                Image(systemName: over ? "checkmark" : "timer").foregroundStyle(T.amber)
            } compactTrailing: {
                if over { Text("Weiter").font(T.font(14, .medium)) }
                else { Text(timerInterval: c.state.start...c.state.end, countsDown: true).monospacedDigit().multilineTextAlignment(.trailing).frame(width: 48) }
            } minimal: {
                Image(systemName: over ? "checkmark" : "timer").foregroundStyle(T.amber)
            }
        }
    }
}
