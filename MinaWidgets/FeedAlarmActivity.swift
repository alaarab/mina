import SwiftUI
import WidgetKit
#if canImport(AlarmKit)
import AlarmKit
import ActivityKit

/// Lock-screen and Dynamic Island face of a snoozed feed alarm.
@available(iOS 26.0, *)
struct FeedAlarmActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: AlarmAttributes<FeedAlarmMetadata>.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "waterbottle.fill").font(.title2).foregroundStyle(MinaTheme.bottle).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(context.attributes.metadata)).font(.headline).fitted(lines: 2)
                    if case .countdown(let countdown) = context.state.mode {
                        Text(timerInterval: remaining(until: countdown.fireDate), countsDown: true).font(.subheadline).monospacedDigit()
                    } else {
                        Text("Time to feed").font(.subheadline)
                    }
                }
                Spacer()
            }
            .padding()
            // iOS cuts off what is taller than 160 points.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .activityBackgroundTint(MinaTheme.card)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "waterbottle.fill").foregroundStyle(MinaTheme.bottle).accessibilityHidden(true) }
                DynamicIslandExpandedRegion(.center) { Text(title(context.attributes.metadata)).fitted(lines: 2).dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
                DynamicIslandExpandedRegion(.trailing) {
                    if case .countdown(let countdown) = context.state.mode {
                        Text(timerInterval: remaining(until: countdown.fireDate), countsDown: true).monospacedDigit()
                    }
                }
            } compactLeading: {
                Image(systemName: "waterbottle.fill").foregroundStyle(MinaTheme.bottle).accessibilityLabel(title(context.attributes.metadata))
            } compactTrailing: {
                if case .countdown(let countdown) = context.state.mode {
                    Text(timerInterval: remaining(until: countdown.fireDate), countsDown: true).monospacedDigit().frame(width: 44)
                }
            } minimal: {
                Image(systemName: "waterbottle.fill").foregroundStyle(MinaTheme.bottle).accessibilityLabel(title(context.attributes.metadata))
            }
        }
    }

    private func title(_ metadata: FeedAlarmMetadata?) -> String { metadata?.title ?? "\(metadata?.babyName ?? "Baby")'s feed" }

    /// Redrawn just after the snooze ran out, the fire date is in the past, and
    /// a range that runs backwards stops the widget process.
    private func remaining(until fireDate: Date) -> ClosedRange<Date> { min(.now, fireDate)...fireDate }
}
#endif
