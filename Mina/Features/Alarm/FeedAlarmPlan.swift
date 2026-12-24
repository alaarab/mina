import Foundation

/// The rules for one baby's feed alarm on this phone: ring it, leave it, or drop it.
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
        var onDutyNow = true
        /// What to do about a feed that comes due in somebody else's shift.
        var backup = Backup.none
        /// Whose shift that is.
        var partner: String?
        /// Quiet when it would ring here, as an alarm or as a backup.
        var quietThen = false
        var quietNow = false
        /// Somebody has this phone in hand: they logged the feed on it just now,
        /// or Mina is on screen.
        var isAttended = false
    }

    /// The phone whose shift it will be may never hear of the feed: iOS wakes
    /// Mina for iCloud when it sees fit, and not at all once Mina has been
    /// force-quit. The phone that knows of it rings later if nobody has.
    enum Backup: Equatable {
        case none      // the partner tapped "I'm on" after it was logged, phone in hand
        case ifArmed   // not this phone's feed; it only keeps what it had
        case wanted    // logged here, or this phone was on, then or now

        /// Logged here is reason enough, whoever's shift it was: no other phone
        /// is sure to know of it. Counting the shift she was fed in, not only the
        /// one now: the 1:50 bottle is often logged at 2:10, after the handover.
        init(takenOverSince: Bool, loggedHere: Bool, onDutyNow: Bool, onDutyWhenFed: Bool) {
            self = takenOverSince ? .none : loggedHere || onDutyNow || onDutyWhenFed ? .wanted : .ifArmed
        }
    }

    /// What this phone remembers about the alarm it last scheduled.
    struct Armed: Equatable {
        /// The feed that alarm was built from.
        var feed: Date?
        var ringsAt: Date?
        var isScheduled = false
        var isBackup = false
        /// At the last look that feed was the partner's to ring for.
        var wasPartners = false
        /// Stopped by hand, with no feed logged since.
        var isDismissed = false
    }

    /// An alarm this close can't be scheduled reliably, and she's up anyway.
    static let shortestLead: TimeInterval = 60
    /// How long after the parent who is on the other one is woken. A bottle is
    /// often logged once it's finished, so less would wake both most nights.
    static let backupDelay: TimeInterval = 30 * 60
    /// A feed this phone hears of late still rings if it came due no longer ago
    /// than this. Anything older is an iCloud catch-up, not a hungry baby.
    static let latestRing: TimeInterval = 60 * 60
    /// How long a parent who logged a feed counts as up and looking at the phone.
    static let stillUp: TimeInterval = 15 * 60
    /// How soon a late one rings: time for the rest of the catch-up, which may
    /// hold a newer feed, to arrive first.
    static let lateLead: TimeInterval = 2 * 60

    static func step(for need: Need, armed: Armed, now: Date, settingsChanged: Bool = false) -> Step {
        guard var due = need.due else { return .clear }
        let sameFeed = armed.feed == need.feed
        let backsUp = !need.onDutyThen && (need.backup == .wanted || need.backup == .ifArmed && sameFeed && armed.isScheduled)
        if backsUp { due += backupDelay }
        let rings = need.onDutyThen || backsUp
        // "I'm on" and "Hand off" change whose feed it is. Just heard of, or just
        // handed over, and already due: late beats never here too, unless the
        // parent is up and looking at it.
        let changedHands = sameFeed && armed.wasPartners == need.onDutyThen
        let ringsLate = (!sameFeed || changedHands) && !settingsChanged && need.onDutyThen && need.onDutyNow && !need.quietNow && !need.isAttended
            && due <= now.addingTimeInterval(shortestLead) && now.timeIntervalSince(due) <= latestRing
        let late = now.addingTimeInterval(lateLead)
        if sameFeed, !settingsChanged {
            // Stopped: it stays stopped until she's fed again. But the parent who
            // stopped it and handed over is going back to bed, and the one it was
            // handed to hasn't been woken.
            if armed.isDismissed, !armed.isScheduled, !changedHands { return .keep }
            // Ringing or snoozed: a screen refresh must not take the snooze away.
            // Handing the shift over does, and leaves a backup.
            if armed.isScheduled, let ringsAt = armed.ringsAt, ringsAt <= now {
                guard rings, !need.quietNow else { return .clear }
                if need.onDutyThen || armed.isBackup { return .keep }
            }
        }
        guard rings, !need.quietThen else { return .clear }
        if sameFeed, armed.isScheduled, let ringsAt = armed.ringsAt {
            if abs(ringsAt.timeIntervalSince(due)) < 1, armed.isBackup == backsUp { return .keep }
            // Her predicted time slid to a moment that's gone: late beats never.
            if !settingsChanged, due <= now.addingTimeInterval(shortestLead), !ringsLate || ringsAt <= late { return .keep }
        }
        if due > now.addingTimeInterval(shortestLead) { return .arm(due) }
        return ringsLate ? .arm(late) : .clear
    }

    /// What the alarm says when it rings.
    static func title(babyName: String, backupFor partner: String?) -> String {
        guard let partner else { return "\(babyName)'s feed" }
        return "Backup for \(partner.isEmpty ? "your partner" : partner)'s shift · \(babyName)'s feed"
    }

    /// Whether a feed settles "the alarm went off, did she eat?". Any feed after
    /// the one the alarm was built from does, including one that started a few
    /// minutes before the alarm was stopped.
    static func answers(feed: Date?, dismissedAt: Date, armedFor: Date?) -> Bool {
        guard let feed else { return false }
        return feed > (armedFor ?? dismissedAt)
    }
}
