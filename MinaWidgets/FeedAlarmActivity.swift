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
            face(context).lockScreen
        } dynamicIsland: { context in
            let face = self.face(context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { face.leading }
                DynamicIslandExpandedRegion(.center) { face.center }
                DynamicIslandExpandedRegion(.trailing) { face.trailing }
            } compactLeading: {
                face.symbolAlone
            } compactTrailing: {
                face.compactTrailing
            } minimal: {
                face.symbolAlone
            }
        }
    }

    private func face(_ context: ActivityViewContext<AlarmAttributes<FeedAlarmMetadata>>) -> FeedAlarmFace {
        let metadata = context.attributes.metadata
        var until: Date?
        if case .countdown(let countdown) = context.state.mode { until = countdown.fireDate }
        return FeedAlarmFace(title: metadata?.title ?? "\(metadata?.babyName ?? "Baby")'s feed", until: until)
    }
}
#endif

/// See `CareTimerFace`.
@MainActor struct FeedAlarmFace {
    let title: String
    /// When it rings again. Nil while it rings.
    let until: Date?

    var lockScreen: some View {
        HStack(spacing: 12) {
            leading.font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).fitted(lines: 2)
                (countdown ?? Text("Time to feed")).font(.subheadline).monospacedDigit().fitted()
            }
            Spacer()
        }
        .padding()
        // iOS cuts off what is taller than 160 points.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .onActivityCard()
    }

    var leading: some View { Image(systemName: "waterbottle.fill").foregroundStyle(MinaTheme.bottle).accessibilityHidden(true).dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
    var center: some View { Text(title).fitted(lines: 2).dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
    var trailing: some View { countdown?.monospacedDigit().fitted().multilineTextAlignment(.trailing).frame(maxWidth: .infinity, alignment: .trailing).dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
    var symbolAlone: some View { Image(systemName: "waterbottle.fill").foregroundStyle(MinaTheme.bottle).accessibilityLabel(title).dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
    var compactTrailing: some View { countdown?.monospacedDigit().fitted().multilineTextAlignment(.trailing).frame(width: 44, alignment: .trailing).dynamicTypeSize(...DynamicTypeSize.xxxLarge) }

    /// Redrawn just after the snooze ran out, the fire date is in the past, and
    /// a range that runs backwards stops the widget process.
    private var countdown: Text? { until.map { Text(timerInterval: min(.now, $0)...$0, countsDown: true) } }
}
