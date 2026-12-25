import Accessibility
import SwiftUI

/// Says something to a parent who uses VoiceOver, for what others see happen: a sheet
/// closes because it saved, a line turns up. Without VoiceOver it does nothing.
enum Announce {
    /// About as long as a sheet takes to close and VoiceOver to say where it is then.
    static let afterASheet = 1.0
    /// After the tapped button has said what became of itself.
    static let afterATap = 0.5

    /// `firmly` it isn't lost in what is being said already.
    static func say(_ words: String, after seconds: Double = 0, firmly: Bool = true) {
        guard !words.isEmpty else { return }
        Task { @MainActor in
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            var announcement = AttributedString(words)
            if firmly { announcement.accessibilitySpeechAnnouncementPriority = .high }
            AccessibilityNotification.Announcement(announcement).post()
        }
    }
}

extension View {
    /// For a line that turns up under what is being typed. A second after the last
    /// change, or it would comment on a number digit by digit. By then it is also
    /// scrolled to in a `showsNewLines` form.
    func saidAloud(_ words: String) -> some View { modifier(NewLine(words: words)) }

    /// For a field and its button on a long screen, a `showsNewLines` one. The keyboard
    /// comes up under the field, so over the button, and a row that turns up further above
    /// pushes both down behind it: the next letter brings them back.
    func staysInView(while isTyping: Bool, typed: String) -> some View { modifier(StaysInView(isTyping: isTyping, typed: typed)) }

    /// For a form whose keyboard, with Save on top of it, leaves a small phone too
    /// little room: whom to call about a fever could come up behind them.
    func showsNewLines() -> some View {
        ScrollViewReader { form in environment(\.showLine, { form.scrollTo($0) }) }
    }
}

private struct NewLine: ViewModifier {
    let words: String
    @Environment(\.showLine) private var showLine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .id(words)
            .task(id: words) {
                guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                withAnimation(reduceMotion ? nil : .default) { showLine(words) }
                Announce.say(words, firmly: false)
            }
    }
}

private struct StaysInView: ViewModifier {
    let isTyping: Bool
    let typed: String
    @Environment(\.showLine) private var showLine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let id = "staysInView"

    func body(content: Content) -> some View {
        content
            .id(Self.id)
            .task(id: isTyping ? typed : nil) {
                // The keyboard takes about that long to come up.
                guard isTyping, (try? await Task.sleep(for: .seconds(0.4))) != nil else { return }
                withAnimation(reduceMotion ? nil : .default) { showLine(Self.id) }
            }
    }
}

private struct ShowLineKey: EnvironmentKey {
    static let defaultValue: (String) -> Void = { _ in }
}

private extension EnvironmentValues {
    var showLine: (String) -> Void {
        get { self[ShowLineKey.self] }
        set { self[ShowLineKey.self] = newValue }
    }
}
