import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// Lock-screen and Dynamic Island timer for an ongoing nursing session or nap.
struct CareTimerActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CareTimerAttributes.self) { context in
            CareTimerFace(context).lockScreen
        } dynamicIsland: { context in
            let face = CareTimerFace(context)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { face.leading }
                DynamicIslandExpandedRegion(.center) { face.center }
                DynamicIslandExpandedRegion(.trailing) { face.trailing }
                DynamicIslandExpandedRegion(.bottom) { face.bottom }
            } compactLeading: {
                face.symbolAlone
            } compactTrailing: {
                face.compactTrailing
            } minimal: {
                face.symbolAlone
            }
            .keylineTint(face.color)
        }
    }
}

/// The card on the Lock Screen, dark whatever the phone is set to. iOS writes on it as in the
/// dark, but took the background as the phone is set: white words on a white card, by day.
/// So neither is left to it. And at 3 AM a light card would glare.
enum ActivityCard {
    static let tint = Color(hex: TextShade.card.dark)
    static let words = Color(hex: 0xF4ECE6)
}

extension View {
    func onActivityCard() -> some View {
        foregroundStyle(ActivityCard.words)
            .environment(\.colorScheme, .dark)
            .activityBackgroundTint(ActivityCard.tint)
            .activitySystemActionForegroundColor(ActivityCard.words)
    }
}

/// What the timer shows in each place. Only iOS can make a Live Activity's context,
/// so this takes what is in it: the Debug app draws these, too (`-open widgets`).
@MainActor struct CareTimerFace {
    let attributes: CareTimerAttributes
    let state: CareTimerAttributes.ContentState
    let isStale: Bool

    var lockScreen: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(color)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).fitted(lines: isStale ? 2 : 1)
                    // On two lines, why a tap wasn't saved pushed the buttons off the bottom.
                    line.font(.subheadline).monospacedDigit().fitted()
                }
                Spacer(minLength: 0)
            }
            // Not the buttons: hidden, nobody could tell what they do.
            .privacySensitive()
            TimerButtons(face: self)
        }
        .padding(.horizontal)
        .padding(.vertical, 14)
        // iOS cuts off what is taller than 160 points, and the buttons are at the bottom.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .onActivityCard()
    }

    // MARK: Dynamic Island

    // Its places stay as they are however large the text is: without a limit the symbols lost their edges.
    var leading: some View { Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true).dynamicTypeSize(...DynamicTypeSize.xxxLarge) }

    var center: some View { Text(title).fitted(lines: 2).dynamicTypeSize(...DynamicTypeSize.xxxLarge) }

    @ViewBuilder var trailing: some View {
        if state.logged == nil { clock.monospacedDigit().fitted().dynamicTypeSize(...DynamicTypeSize.xxxLarge) }
    }

    var bottom: some View {
        VStack(spacing: 8) {
            Text(state.problem ?? state.detail).font(.caption).foregroundStyle(.secondary).fitted()
            TimerButtons(face: self)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// Beside the camera, and all there is while another app has the island.
    var symbolAlone: some View { Image(systemName: symbol).foregroundStyle(color).accessibilityLabel(title).dynamicTypeSize(...DynamicTypeSize.xxxLarge) }

    var compactTrailing: some View {
        Group {
            if state.logged != nil {
                Image(systemName: "checkmark").accessibilityHidden(true)
            } else if isStale {
                // The other half of the island says what it is about.
                Image(systemName: "clock.badge.questionmark").accessibilityHidden(true)
            } else {
                Text(timerInterval: state.startedAt...state.startedAt.addingTimeInterval(8 * 60 * 60), countsDown: false, showsHours: true)
                    .font(.system(size: 12, weight: .medium)).monospacedDigit()
                    // Apple gives this side 52 points on most iPhones.
                    .fitted(to: 0.7).frame(width: 50)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    // MARK: Words

    /// "14:05 · Left", or how the last tap went.
    private var line: Text {
        if let problem = state.problem { return Text(problem) }
        return state.logged == nil ? clock + Text(" · \(state.detail)") : Text(state.detail)
    }

    /// It counts for eight hours, the most a Live Activity runs. After that "8:00:00"
    /// stood there as how long she had slept, however late it was.
    private var clock: Text {
        let start = state.startedAt
        return isStale ? Text("Since ") + Text(start, style: .time) : Text(timerInterval: start...start.addingTimeInterval(8 * 60 * 60), countsDown: false)
    }

    fileprivate var isNursing: Bool { attributes.kind == EntryKind.nursing.rawValue }
    private var symbol: String { isNursing ? "heart.fill" : "moon.zzz.fill" }
    var color: Color { isNursing ? MinaTheme.nursing : MinaTheme.sleep }
    private var title: String {
        if let logged = state.logged { return logged }
        if isStale { return "Open Mina to check this timer" }
        return isNursing ? "Nursing \(attributes.babyName)" : "\(attributes.babyName) is asleep"
    }
}

extension CareTimerFace {
    init(_ context: ActivityViewContext<CareTimerAttributes>) { self.init(attributes: context.attributes, state: context.state, isStale: context.isStale) }
}

/// What Today has for a running timer, without opening Mina for it. Gone once it
/// has ended, and once nobody can say whether it still runs: then the words ask to
/// look at it in Mina.
private struct TimerButtons: View {
    let face: CareTimerFace

    var body: some View {
        if face.state.logged == nil, !face.isStale {
            let timer = face.attributes.entryID
            HStack(spacing: 10) {
                if face.isNursing {
                    TimerButton(intent: TimerSwitchSideIntent(timer: timer, to: face.state.nextSide), title: "Switch side", color: MinaTheme.nursing, isMain: false)
                    TimerButton(intent: TimerEndIntent(timer: timer), title: "Done", spoken: "Done nursing", color: MinaTheme.nursing)
                } else {
                    TimerButton(intent: TimerEndIntent(timer: timer), title: "Woke up", color: MinaTheme.sleep)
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
            Text(title).font(.subheadline.weight(.semibold)).fitted(to: 0.7)
                .foregroundStyle(isMain ? MinaTheme.onFill : ActivityCard.words)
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
