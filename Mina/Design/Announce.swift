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
    /// change, or it would comment on a number digit by digit.
    func saidAloud(_ words: String) -> some View {
        task(id: words) {
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
            Announce.say(words, firmly: false)
        }
    }
}
