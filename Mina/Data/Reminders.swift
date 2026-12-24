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
        for baby in babies { if let request = feedRequest(for: baby, now: now) { center.add(request) } }
    }

    /// For a feed due in the partner's shift this one comes later, by the same
    /// rule as the alarm (`FeedAlarmPlan.Backup`): iCloud may not have reached
    /// their phone. An alarm on this phone backs up by itself.
    static func feedRequest(for baby: FeedAlerts.Outlook, alarmRings: Bool = FeedAlarm.canRing, now: Date = .now) -> UNNotificationRequest? {
        guard feedRemindersOn, let prediction = baby.reminder, baby.reminderPartner == nil || !alarmRings else { return nil }
        let delay = baby.reminderPartner == nil ? 0 : FeedAlarmPlan.backupDelay
        let date = prediction.expectedAt.addingTimeInterval(delay)
        guard date > now.addingTimeInterval(60), !Quiet.isQuiet(at: date) else { return nil }
        let content = UNMutableNotificationContent()
        content.title = "\(baby.babyName) is probably getting hungry"
        content.body = "Last feed was \(Format.duration(prediction.interval)) ago, going by \(prediction.basis)."
        if let partner = baby.reminderPartner {
            content.title = "No feed logged for \(baby.babyName) yet"
            content.body = "It's \(partner.isEmpty ? "your partner" : partner)'s shift, and she was probably due at \(Format.time(prediction.expectedAt)). This is a backup in case their phone hasn't heard."
        }
        content.sound = .default
        content.threadIdentifier = "reminders"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: date.timeIntervalSince(now), repeats: false)
        return UNNotificationRequest(identifier: "\(feedIdentifier).\(baby.babyID)", content: content, trigger: trigger)
    }
}
