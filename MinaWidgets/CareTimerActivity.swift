import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Lock-screen and Dynamic Island timer for an ongoing nursing session or nap.
struct CareTimerActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CareTimerAttributes.self) { context in
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Image(systemName: symbol(context.attributes.kind))
                        .font(.title2)
                        .foregroundStyle(color(context.attributes.kind))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(context)).font(.headline).fitted(lines: context.isStale ? 2 : 1)
                        // On two lines, why a tap wasn't saved pushed the buttons off the bottom.
                        line(context).font(.subheadline).monospacedDigit().fitted()
                    }
                    Spacer(minLength: 0)
                }
                // Not the buttons: hidden, nobody could tell what they do.
                .privacySensitive()
                TimerButtons(context: context)
            }
            .padding(.horizontal)
            .padding(.vertical, 14)
            // iOS cuts off what is taller than 160 points, and the buttons are at the bottom.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .activityBackgroundTint(MinaTheme.card)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: symbol(context.attributes.kind)).foregroundStyle(color(context.attributes.kind))
                        .accessibilityHidden(true)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(title(context)).fitted(lines: 2).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.logged == nil { clock(context).monospacedDigit().fitted().dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        Text(context.state.problem ?? context.state.detail).font(.caption).foregroundStyle(.secondary).fitted()
                        TimerButtons(context: context)
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
            } compactLeading: {
                Image(systemName: symbol(context.attributes.kind)).foregroundStyle(color(context.attributes.kind))
                    .accessibilityLabel(title(context))
            } compactTrailing: {
                if context.state.logged != nil {
                    Image(systemName: "checkmark").accessibilityHidden(true)
                } else if context.isStale {
                    // The other half of the island says what it is about.
                    Image(systemName: "clock.badge.questionmark").accessibilityHidden(true)
                } else {
                    Text(timerInterval: context.state.startedAt...context.state.startedAt.addingTimeInterval(8 * 60 * 60), countsDown: false, showsHours: true)
                        .font(.system(size: 12, weight: .medium)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7).frame(width: 56)
                }
            } minimal: {
                Image(systemName: symbol(context.attributes.kind)).foregroundStyle(color(context.attributes.kind))
                    .accessibilityLabel(title(context))
            }
            .keylineTint(color(context.attributes.kind))
        }
    }

    /// "14:05 · Left", or how the last tap went.
    private func line(_ context: ActivityViewContext<CareTimerAttributes>) -> Text {
        if let problem = context.state.problem { return Text(problem) }
        return context.state.logged == nil ? clock(context) + Text(" · \(context.state.detail)") : Text(context.state.detail)
    }

    /// It counts for eight hours, the most a Live Activity runs. After that "8:00:00"
    /// stood there as how long she had slept, however late it was.
    private func clock(_ context: ActivityViewContext<CareTimerAttributes>) -> Text {
        let start = context.state.startedAt
        return context.isStale ? Text("Since ") + Text(start, style: .time) : Text(timerInterval: start...start.addingTimeInterval(8 * 60 * 60), countsDown: false)
    }

    private func symbol(_ kind: String) -> String { kind == EntryKind.nursing.rawValue ? "heart.fill" : "moon.zzz.fill" }
    private func color(_ kind: String) -> Color { kind == EntryKind.nursing.rawValue ? MinaTheme.nursing : MinaTheme.sleep }
    private func title(_ context: ActivityViewContext<CareTimerAttributes>) -> String {
        if let logged = context.state.logged { return logged }
        if context.isStale { return "Open Mina to check this timer" }
        let name = context.attributes.babyName
        return context.attributes.kind == EntryKind.nursing.rawValue ? "Nursing \(name)" : "\(name) is asleep"
    }
}

/// What Today has for a running timer, without opening Mina for it. Gone once it
/// has ended, and once nobody can say whether it still runs: then the words ask to
/// look at it in Mina.
private struct TimerButtons: View {
    let context: ActivityViewContext<CareTimerAttributes>

    var body: some View {
        if context.state.logged == nil, !context.isStale {
            HStack(spacing: 10) {
                if context.attributes.kind == EntryKind.nursing.rawValue {
                    TimerButton(intent: TimerSwitchSideIntent(timer: context.attributes.entryID, to: context.state.nextSide), title: "Switch side", color: MinaTheme.nursing, isMain: false)
                    TimerButton(intent: TimerEndIntent(timer: context.attributes.entryID), title: "Done", spoken: "Done nursing", color: MinaTheme.nursing)
                } else {
                    TimerButton(intent: TimerEndIntent(timer: context.attributes.entryID), title: "Woke up", color: MinaTheme.sleep)
                }
            }
        }
    }
}

private struct TimerButton<Intent: AppIntent>: View {
    let intent: Intent
    let title: String
    var spoken: String?
    let color: Color
    var isMain = true

    var body: some View {
        Button(intent: intent) {
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(isMain ? MinaTheme.onFill : MinaTheme.text)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isMain ? color : color.opacity(0.22), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken ?? title)
        // Voice Control goes by what is on the button.
        .accessibilityInputLabels([title])
    }
}
