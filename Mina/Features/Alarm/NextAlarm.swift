import Combine
import Foundation

/// What this phone will do about a baby's next feed, for Today to say. Read back
/// from what Mina last set and iOS still holds, never from the prediction: a
/// parent goes back to sleep on it.
enum NextAlarm: Equatable {
    case alarm(Date)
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
        case partners(String)
        case quiet(Date)
        /// It should be there, and iOS doesn't have it.
        case missing
    }

    /// `held` are the alarms iOS has, nil when it can't say, and `pending` the
    /// notifications. Nil when there is nothing to say, or nothing sure.
    static func find(for baby: FeedAlerts.Outlook, held: [UUID]?, pending: Set<String>, isSupported: Bool = FeedAlarm.isSupported, now: Date = .now) -> NextAlarm? {
        guard baby.alarm.feed != nil else { return nil }
        let isAlarm = isSupported && (FeedAlarm.isOn || !Reminders.feedRemindersOn)
        let slot = FeedAlarmSlot(babyID: baby.babyID)
        if isSupported, FeedAlarm.isOn {
            guard let held else { return nil }
            if let set = slot.scheduled(among: held) {
                if set.date <= now { return .snoozed }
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
        if wasStopped || due <= now.addingTimeInterval(FeedAlarmPlan.shortestLead) { return .past }
        if !need.onDutyThen { return .partners(need.partner ?? "") }
        return Quiet.isQuiet(at: due) ? .quiet(due) : .missing
    }

    // MARK: In words

    /// One line, in the words of the switch in Settings.
    var text: String {
        switch self {
        case .alarm(let date): return "Alarm at \(Format.time(date))"
        case .snoozed: return "Alarm snoozed"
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
            case .partners(let name): return "\(none) here: \(name.isEmpty ? "your partner" : name) is on then"
            case .quiet(let due): return "\(none): this phone is quiet at \(Format.time(due))"
            case .missing: return "\(none): iOS didn't set it"
            }
        }
    }

    var symbol: String {
        switch self {
        case .alarm, .snoozed, .backup(_, isAlarm: true, partner: _): return "alarm"
        case .reminder, .backup: return "bell"
        case .none: return "bell.slash"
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
        case .snoozed: return true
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
        let found = Dictionary(babies.compactMap { baby in NextAlarm.find(for: baby, held: held, pending: pending, now: now).map { (baby.babyID, $0) } }) { first, _ in first }
        if shared.found != found { shared.found = found }
    }
}
