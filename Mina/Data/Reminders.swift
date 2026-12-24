import Foundation
import UserNotifications

/// The scheduled notification the app keeps for each baby: "a feed is probably
/// due". `FeedAlerts` tears them down and re-makes them from the current
/// predictions every time the log changes, on whichever phone that happened, so
/// there's never more than one pending for a baby and it's never stale.

/// One pending "feed is due" notification per baby, replaced every time the log
/// changes.
enum Reminders {
    static let feedKey = "feedReminders"
    private static let feedIdentifier = "next-feed"   // on its own, from before each baby had one

    static var feedRemindersOn: Bool {
        get { Prefs.defaults.bool(forKey: feedKey) }
        set { Prefs.defaults.set(newValue, forKey: feedKey) }
    }

    static func scheduleFeeds(_ babies: [FeedAlerts.Outlook], forgetting gone: [String], now: Date = .now) {
        let identifiers = (babies.map(\.babyID) + gone).map { "\(feedIdentifier).\($0)" }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [feedIdentifier] + identifiers)
        for id in gone { Prefs.defaults.removeObject(forKey: "\(lastKey).\(id)") }
        for baby in babies { if let request = feedRequest(for: baby, now: now) { center.add(request) } }
    }

    // MARK: What was last set

    private static let lastKey = "feedReminder"

    /// Without it, a reminder that is due the moment the shift is handed over
    /// would come again with every change to the log, or not at all.
    private static func last(for babyID: String, now: Date) -> FeedAlarmPlan.Armed {
        let stored = Prefs.defaults.dictionary(forKey: "\(lastKey).\(babyID)") ?? [:]
        let date = stored["date"] as? Date, partners = stored["partners"] as? Bool ?? false
        return .init(feed: stored["feed"] as? Date, ringsAt: date, isScheduled: date.map { $0 > now } ?? false, isBackup: partners, wasPartners: partners)
    }

    private static func remember(_ baby: FeedAlerts.Outlook, date: Date?) {
        var stored: [String: Any] = ["partners": !baby.reminderNeed.onDutyThen]
        stored["feed"] = baby.reminderNeed.feed
        stored["date"] = date
        let key = "\(lastKey).\(baby.babyID)"
        if !NSDictionary(dictionary: Prefs.defaults.dictionary(forKey: key) ?? [:]).isEqual(to: stored) { Prefs.defaults.set(stored, forKey: key) }
    }

    // MARK: The next one

    /// By the alarm's own rules. For a feed due in the partner's shift it comes
    /// later: iCloud may not have reached their phone. An alarm on this phone
    /// backs up by itself.
    private static func feedDate(for baby: FeedAlerts.Outlook, last: FeedAlarmPlan.Armed, alarmRings: Bool, now: Date) -> Date? {
        guard feedRemindersOn, baby.reminder != nil, baby.reminderNeed.onDutyThen || !alarmRings else { return nil }
        switch FeedAlarmPlan.step(for: baby.reminderNeed, armed: last, now: now) {
        case .arm(let date): return date
        case .keep: return last.ringsAt.flatMap { $0 > now ? $0 : nil }
        case .clear: return nil
        }
    }

    static func feedRequest(for baby: FeedAlerts.Outlook, alarmRings: Bool = FeedAlarm.canRing, now: Date = .now) -> UNNotificationRequest? {
        let date = feedDate(for: baby, last: last(for: baby.babyID, now: now), alarmRings: alarmRings, now: now)
        remember(baby, date: date)
        guard let date, let prediction = baby.reminder else { return nil }
        let content = UNMutableNotificationContent()
        content.title = "\(baby.babyName) is probably getting hungry"
        content.body = "Last feed was \(Format.duration(prediction.interval + date.timeIntervalSince(prediction.expectedAt))) ago, going by \(prediction.basis)."
        if !baby.reminderNeed.onDutyThen {
            let partner = baby.reminderNeed.partner ?? ""
            content.title = "No feed logged for \(baby.babyName) yet"
            content.body = "It's \(partner.isEmpty ? "your partner" : partner)'s shift, and she was probably due at \(Format.time(prediction.expectedAt)). This is a backup in case their phone hasn't heard."
        }
        content.sound = .default
        content.threadIdentifier = "reminders"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSince(now)), repeats: false)
        return UNNotificationRequest(identifier: "\(feedIdentifier).\(baby.babyID)", content: content, trigger: trigger)
    }
}
