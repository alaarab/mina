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
        /// When her last feed started, and the id of its entry.
        var feed: Date?
        var entry: String?
        /// When the alarm for it should ring; nil with the alarm off or nothing to go by.
        var due: Date?
        /// Whether this phone is on when the alarm would ring. The shift that
        /// matters is the one at ring time: a feed at 12:30 rings at 3:30, in the
        /// next person's block.
        var onDutyThen = true
        var onDutyNow = true
        /// What decides that; see `Shifts.hands`.
        var hands: String?
        /// The partner tapped "I'm on", so their phone knows that they are.
        var isPartnersByHand = false
        /// Nobody has claimed that time, so every phone is on.
        var isAnyones = false
        /// The same for the time it is now.
        var isAnyonesNow = false
        /// There is another parent, whose phone could be ringing too.
        var hasPartner = false
        /// What to do about a feed that comes due in somebody else's shift.
        var backup = Backup.none
        /// When this phone is on next, if by the longest "Ring after" she would be due
        /// by then. The other phone can be set to that, and it leaves her to this one.
        var nextTurn: Date?
        /// Whose shift that is; empty when their phone has no name.
        var partner: String?
        /// Somebody has this phone in hand: they logged the feed on it just now,
        /// or Mina is on screen.
        var isAttended = false
    }

    /// Whose feed it is to ring for.
    enum Turn: String {
        case mine, everyones, partners
        /// It came due while it was this parent's alone, and then they tapped "Hand
        /// off". With no schedule nobody is on after that, and with one their own
        /// block can be over. This phone has had its ring, and only backs up the
        /// other.
        case handedOff

        var isBackup: Bool { self == .partners || self == .handedOff }
    }

    /// Closer together than this they are one meal, as for `Predictor`: she was
    /// topped up, or both parents logged it.
    static let oneMeal: TimeInterval = 20 * 60

    private static func isSameMeal(_ need: Need, _ armed: Armed) -> Bool {
        guard let feed = need.feed, let other = armed.feed else { return need.feed == armed.feed }
        return abs(feed.timeIntervalSince(other)) < oneMeal
    }

    /// Also the one entry whose time was corrected since, and a feed heard of only
    /// now that was due by the time the alarm rang: whoever stopped it has seen to
    /// that one too.
    private static func isSameFeed(_ need: Need, _ armed: Armed) -> Bool {
        if armed.isDismissed, let due = need.due, let rang = armed.ringsAt, due <= rang { return true }
        return isSameMeal(need, armed) || need.entry != nil && need.entry == armed.entry
    }

    /// "I'm on", "Hand off" or a new schedule. A time corrected by a few minutes
    /// can make it the other's feed as well, and is nobody handing over.
    private static func changedHands(_ need: Need, _ armed: Armed) -> Bool {
        armed.hands == nil || armed.hands != need.hands
    }

    static func turn(for need: Need, armed: Armed, now: Date) -> Turn? {
        guard let due = need.due else { return nil }
        if !need.onDutyThen { return .partners }
        let isAnothers = need.isAnyones || need.isAnyonesNow ? need.hasPartner : !need.onDutyNow
        let wasMine = isSameFeed(need, armed) && (armed.turn == .mine && changedHands(need, armed) || armed.turn == .handedOff)
        if wasMine, isAnothers, due <= now || armed.isDismissed { return .handedOff }
        return need.isAnyones ? .everyones : .mine
    }

    /// The phone whose shift it will be may never hear of the feed: iOS wakes
    /// Mina for iCloud when it sees fit, and not at all once Mina has been
    /// force-quit. The phone that knows of it rings later if nobody has.
    enum Backup: Equatable {
        case none      // the partner tapped "I'm on" after it was logged, phone in hand
        case ifArmed   // not this phone's feed, unless it had it until now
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
        var entry: String?
        var ringsAt: Date?
        var isScheduled = false
        var isBackup = false
        /// Whose that feed was at the last look, and what decided it; nil when it
        /// hasn't been noted.
        var turn: Turn?
        var hands: String?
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

    static func step(for need: Need, armed: Armed, now: Date, settingsChanged: Bool = false,
                     isQuiet: (Date) -> Bool = { Quiet.isQuiet(at: $0) }) -> Step {
        guard let due = need.due, let turn = turn(for: need, armed: armed, now: now) else { return .clear }
        let sameFeed = isSameFeed(need, armed), wasCorrected = sameFeed && !isSameMeal(need, armed)
        let soon = now.addingTimeInterval(shortestLead), late = now.addingTimeInterval(lateLead)
        let isRinging = armed.isScheduled && armed.ringsAt.map { $0 <= now } ?? false
        // "I'm on" and "Hand off" change whose feed it is, also after it was due.
        let gaveUp = sameFeed && armed.turn?.isBackup == false && turn.isBackup && changedHands(need, armed)
        // Not for a parent who was woken for it and stopped that: they know of it.
        let tookOn = sameFeed && armed.turn == .partners && !turn.isBackup && !armed.isDismissed

        var backsUp = turn == .handedOff
            || turn == .partners && (need.backup == .wanted || need.backup == .ifArmed && sameFeed && (armed.isScheduled || gaveUp && !need.isPartnersByHand))
        var time = backsUp ? due.addingTimeInterval(backupDelay) : due
        // Due before its shift by this phone and in it by the other, she is left to
        // each other by both. No phone knows what the other is set to, so the one
        // that is on next asks half an hour into its shift.
        if turn == .partners, need.backup == .ifArmed, let asks = need.nextTurn?.addingTimeInterval(backupDelay), !backsUp || armed.ringsAt.map({ $0 >= asks }) ?? false {
            (backsUp, time) = (true, asks)
        }
        let rings = backsUp || !turn.isBackup
        // Handed over later than that, the partner's phone gets its half hour still.
        if backsUp, gaveUp, !(armed.isScheduled && armed.isBackup), time <= soon, now.timeIntervalSince(due) <= latestRing {
            time = now.addingTimeInterval(backupDelay)
        }
        // Just heard of, just handed over, or corrected before it rang, and already
        // due. Late beats never here too, unless the parent is up and looking at it.
        // Also for a feed due in the shift before, once the backup's half hour has
        // passed: this is the phone that is on now.
        let isNews = !sameFeed || tookOn || wasCorrected && !armed.isDismissed && !isRinging
        let ringsLate = isNews && !settingsChanged && rings && need.onDutyNow && !need.isAttended
            && due <= soon && now.timeIntervalSince(due) <= latestRing && ![time, now, late].contains(where: isQuiet)

        if sameFeed, !settingsChanged {
            // Stopped: it stays stopped until she's fed again, or turns out not to
            // have been due yet when it rang. But the parent who stopped it and handed
            // over is going back to bed, and the one it was handed to hasn't been
            // woken.
            if armed.isDismissed, !armed.isScheduled, !gaveUp, !tookOn, !(wasCorrected && armed.ringsAt.map { $0 < due } ?? true) { return .keep }
            // Ringing or snoozed: a screen refresh must not take the snooze away.
            // Handing the shift over does, and leaves a backup, and so does a pause by
            // hand, which makes the time it rang quiet too. Quiet hours that began
            // since don't: whoever snoozed it counts on it coming back.
            if isRinging {
                guard rings, !isQuiet(now) || !isQuiet(armed.ringsAt ?? now) else { return .clear }
                // Unless it rang too early: corrected since, she isn't due for a while.
                let rangTooEarly = wasCorrected && time > soon && armed.ringsAt.map { $0 < due } ?? false
                if !rangTooEarly, armed.isBackup || !backsUp || !changedHands(need, armed) { return .keep }
            }
        }
        guard rings else { return .clear }
        if sameFeed, armed.isScheduled, let ringsAt = armed.ringsAt {
            let isRight = abs(ringsAt.timeIntervalSince(time)) < 1 && armed.isBackup == backsUp
            // Her predicted time slid to a moment that's gone: late beats never.
            let isBetterThanNone = !settingsChanged && time <= soon && (!ringsLate || ringsAt <= late)
            if isRight || isBetterThanNone { return isQuiet(ringsAt) ? .clear : .keep }
        }
        if time > soon { return isQuiet(time) ? .clear : .arm(time) }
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
