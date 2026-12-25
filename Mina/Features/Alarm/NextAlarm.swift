import Combine
import CoreData
import Foundation

/// What this phone will do about a baby's next feed, for Today to say. Read back
/// from what Mina last set and iOS still holds, never from the prediction: a
/// parent goes back to sleep on it.
enum NextAlarm: Equatable {
    case alarm(Date)
    /// It is ringing, or nobody stopped it.
    case wentOff(Date)
    case snoozed
    /// A notification, which silent mode keeps quiet.
    case reminder(Date)
    /// For a feed due while the other parent is on; nil after handing off.
    case backup(Date, isAlarm: Bool, partner: String?)
    case none(Why, isAlarm: Bool)

    enum Why: Equatable {
        case off
        /// On for another child here, and not for this one. See `FeedAlerts.wants`.
        case offForHer(String)
        /// iOS lets Mina ring no alarm, or show no notification.
        case blocked
        /// It has rung, or was due before this phone heard of the feed.
        case past
        /// "Ring after: Predicted", with too little to go by.
        case noGuess
        /// The other parent is on when she is due, or is on now and she was due before.
        case partners(String, at: Date?)
        case quiet(Date)
        /// It should be there, and iOS doesn't have it.
        case missing(Date)
    }

    /// What a tap can do about there being none.
    enum Fix: Equatable { case turnOn, openSettings, tryAgain }

    var fix: Fix? {
        guard case .none(let why, _) = self else { return nil }
        switch why {
        case .off, .offForHer: return .turnOn
        case .blocked: return .openSettings
        case .missing: return .tryAgain
        case .past, .noGuess, .partners, .quiet: return nil
        }
    }

    /// `Fix.turnOn`. Off for her only, the switch for all of them stays as it is:
    /// it can be the reminder that is on, with no alarm wanted for anybody.
    func turnOn(for baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared, now: Date = .now) {
        if case .none(.off, let isAlarm) = self {
            if isAlarm { FeedAlarm.isOn = true } else { Reminders.feedRemindersOn = true }
        }
        FeedAlerts.turnOnForHer(baby, in: context, logbook: logbook, now: now)
    }

    /// `held` are the alarms iOS has, nil when it can't say, `snoozed` those of them
    /// that are, and `pending` the notifications. Nil when there is nothing to say,
    /// or nothing sure.
    static func find(for baby: FeedAlerts.Outlook, held: [UUID]?, snoozed: [UUID] = [], pending: Set<String>, isSupported: Bool = FeedAlarm.isSupported, now: Date = .now) -> NextAlarm? {
        guard baby.alarm.feed != nil else { return nil }
        let isAlarm = isSupported && (FeedAlarm.isOn || !Reminders.feedRemindersOn)
        let slot = FeedAlarmSlot(babyID: baby.babyID)
        if isSupported, FeedAlarm.isOn {
            guard let held else { return nil }
            if let set = slot.scheduled(among: held) {
                if set.date <= now { return snoozed.contains(set.id) ? .snoozed : .wentOff(set.date) }
                return set.turn?.isBackup == true ? .backup(set.date, isAlarm: true, partner: partner(baby.alarm, set.turn)) : .alarm(set.date)
            }
        }
        if Reminders.feedRemindersOn, !Reminders.areRefused, let set = Reminders.scheduled(for: baby.babyID, among: pending, now: now) {
            return set.turn?.isBackup == true ? .backup(set.date, isAlarm: false, partner: partner(baby.reminderNeed, set.turn)) : .reminder(set.date)
        }
        return .none(why(baby, isAlarm: isAlarm, wasStopped: isAlarm && slot.wasStopped(for: baby.alarm.feed), now: now), isAlarm: isAlarm)
    }

    private static func partner(_ need: FeedAlarmPlan.Need, _ turn: FeedAlarmPlan.Turn?) -> String? { turn == .handedOff ? nil : need.partner ?? "" }

    private static func why(_ baby: FeedAlerts.Outlook, isAlarm: Bool, wasStopped: Bool, now: Date) -> Why {
        guard isAlarm ? FeedAlarm.isOn : Reminders.feedRemindersOn else { return .off }
        if !baby.isWanted { return .offForHer(baby.babyName) }
        if isAlarm ? Prefs.defaults.bool(forKey: FeedAlarm.blockedKey) : Reminders.areRefused { return .blocked }
        let need = isAlarm ? baby.alarm : baby.reminderNeed
        guard let due = need.due else { return isAlarm ? .noGuess : .past }
        // Before "until the next feed is logged": to the parent who isn't on, that
        // reads as if nothing rang for her anywhere.
        let isAhead = due > now.addingTimeInterval(FeedAlarmPlan.shortestLead)
        if isAhead ? !need.onDutyThen : !need.onDutyNow { return .partners(need.partner ?? "", at: isAhead ? due : nil) }
        if wasStopped || !isAhead { return .past }
        return Quiet.isQuiet(at: due) ? .quiet(due) : .missing(due)
    }

    // MARK: In words

    /// One line, in the words of the switch in Settings.
    var text: String {
        switch self {
        case .alarm(let date): return "Alarm at \(Format.time(date))"
        case .wentOff(let date): return "Alarm went off at \(Format.time(date))"
        case .snoozed: return "Alarm snoozed, rings again within 10 min"
        case .reminder(let date): return "Reminder at \(Format.time(date)), not an alarm"
        case .backup(let date, let isAlarm, let partner):
            let backup = "Backup \(isAlarm ? "alarm" : "reminder") at \(Format.time(date))"
            return partner.map { "\(backup), for \($0.isEmpty ? "your partner" : $0)'s shift" } ?? backup
        case .none(let why, let isAlarm):
            let none = "No \(isAlarm ? "alarm" : "reminder")"
            switch why {
            case .off: return isAlarm ? "Feed alarm is off on this phone" : "Feed reminder is off on this phone"
            case .offForHer(let name): return "Feed \(isAlarm ? "alarm" : "reminder") is off for \(name) on this phone"
            case .blocked: return "\(none): \(isAlarm ? "alarms" : "notifications") are off for Mina"
            case .past: return "\(none) until the next feed is logged"
            case .noGuess: return "\(none) yet: too few feeds to go by"
            case .partners(let name, let due):
                return "\(none) on this phone" + (due.map { ": \(name.isEmpty ? "your partner" : name) is on at \(Format.time($0))" } ?? "")
            case .quiet(let due): return "\(none): this phone is quiet at \(Format.time(due))"
            case .missing: return "\(none): iOS didn't set it"
            }
        }
    }

    /// Once "Try again" has changed nothing. Half asleep, a parent needs the way
    /// out, not the reason.
    var textAfterTrying: String {
        guard case .none(.missing(let due), _) = self else { return text }
        return "iOS didn't set it this time either. Set an alarm in the Clock app for \(Format.time(due))"
    }

    var symbol: String {
        if case .none = self { return "bell.slash" }
        return isAlarm ? "alarm" : "bell"
    }

    /// Whether something else on Today says the same: the notice about this
    /// phone's shift, that it is quiet until `quietUntil`, or "Did she eat?", which is
    /// there because no other alarm is set until she has.
    func isSaid(byNotice: Bool, quietUntil: Date?, asksIfSheAte: Bool = false) -> Bool {
        guard case .none(let why, _) = self else { return false }
        switch why {
        case .off, .offForHer, .blocked: return byNotice
        case .quiet(let due): return byNotice || quietUntil.map { due < $0 } ?? false
        case .past: return asksIfSheAte
        case .noGuess, .partners, .missing: return false
        }
    }

    /// The full-screen alarm, or the notification.
    var isAlarm: Bool {
        switch self {
        case .alarm, .wentOff, .snoozed: return true
        case .reminder: return false
        case .backup(_, let isAlarm, _), .none(_, let isAlarm): return isAlarm
        }
    }

    var isOff: Bool {
        switch self {
        case .none(.off, _), .none(.offForHer, _): return true
        default: return false
        }
    }

    /// Whether it is time to look again.
    func isOver(_ now: Date) -> Bool {
        switch self {
        case .alarm(let date), .reminder(let date), .backup(let date, _, _): return date <= now
        case .wentOff, .snoozed: return true
        case .none: return false
        }
    }
}

/// As of the last time Mina set the alarms, for each baby.
@MainActor
final class NextAlarms: ObservableObject {
    static let shared = NextAlarms()
    @Published private(set) var found: [String: NextAlarm] = [:]

    static func look(at babies: [FeedAlerts.Outlook]) async {
        let held = FeedAlarm.held(), pending = await Reminders.pending(), now = Date.now
        let found = Dictionary(babies.compactMap { baby in NextAlarm.find(for: baby, held: held?.all, snoozed: held?.snoozed ?? [], pending: pending, now: now).map { (baby.babyID, $0) } }) { first, _ in first }
        if shared.found != found { shared.found = found }
    }
}
