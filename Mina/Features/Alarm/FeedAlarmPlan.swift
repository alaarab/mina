import Foundation

/// The rules for this phone's one feed alarm: ring it, leave it, or drop it.
/// Plain values in and out, with no AlarmKit or Core Data in sight, so every
/// case that would wake a parent wrongly, or not at all, is tested directly.
enum FeedAlarmPlan {
    enum Step: Equatable {
        case keep          // what's scheduled (or stopped) is still right
        case clear         // nothing should ring for this feed on this phone
        case arm(Date)     // replace whatever is there with an alarm at this time
    }

    /// What the log, the shifts and quiet ask for.
    struct Need: Equatable {
        /// When her last feed started.
        var feed: Date?
        /// When the alarm for it should ring; nil with the alarm off or nothing to go by.
        var due: Date?
        /// Whether this phone is on, and quiet, when the alarm would ring. The
        /// shift that matters is the one at ring time: a feed at 12:30 rings at
        /// 3:30, in the next person's block.
        var onDutyThen = true
        var quietThen = false
        var quietNow = false
    }

    /// What this phone remembers about the alarm it last scheduled.
    struct Armed: Equatable {
        /// The feed that alarm was built from.
        var feed: Date?
        var ringsAt: Date?
        var isScheduled = false
        /// Stopped by hand, with no feed logged since.
        var isDismissed = false
    }

    /// An alarm this close can't be scheduled reliably, and she's up anyway.
    static let shortestLead: TimeInterval = 60

    static func step(for need: Need, armed: Armed, now: Date, settingsChanged: Bool = false) -> Step {
        guard let due = need.due else { return .clear }
        let sameFeed = armed.feed == need.feed
        if sameFeed, !settingsChanged {
            // Stopped: it stays stopped until she's fed again.
            if armed.isDismissed, !armed.isScheduled { return .keep }
            // Ringing or snoozed: a screen refresh must not take the snooze away.
            if armed.isScheduled, let ringsAt = armed.ringsAt, ringsAt <= now {
                return need.onDutyThen && !need.quietNow ? .keep : .clear
            }
        }
        guard need.onDutyThen, !need.quietThen else { return .clear }
        if sameFeed, armed.isScheduled, let ringsAt = armed.ringsAt {
            if abs(ringsAt.timeIntervalSince(due)) < 1 { return .keep }
            // Her predicted time slid to a moment that's gone: late beats never.
            if !settingsChanged, due <= now.addingTimeInterval(shortestLead) { return .keep }
        }
        return due > now.addingTimeInterval(shortestLead) ? .arm(due) : .clear
    }

    /// Whether a feed settles "the alarm went off, did she eat?". Any feed after
    /// the one the alarm was built from does, including one that started a few
    /// minutes before the alarm was stopped.
    static func answers(feed: Date?, dismissedAt: Date, armedFor: Date?) -> Bool {
        guard let feed else { return false }
        return feed > (armedFor ?? dismissedAt)
    }
}
