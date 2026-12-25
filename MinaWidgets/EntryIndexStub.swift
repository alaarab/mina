import Foundation

/// The app indexes entries for Spotlight; widgets don't.
enum EntryIndex {
    static func refresh() {}
}

/// Widget and control intents run in the app's process, where the alarm lives;
/// the extension only compiles them.
enum FeedAlerts {
    static func settle() async {}
}

enum CareTimerActivities {
    static func settle() async {}
    static func tapped(_ timer: UUID, _ work: @MainActor () -> TimerTap.Answer) async {}
}

