import CoreData
import Foundation
import UserNotifications

/// Duty may change between the predicted reminder and the fixed-gap alarm.
struct FeedAlerts {
    let alarmDate: Date?
    let reminder: FeedPrediction?

    init(for baby: Baby, lastFeed: Date?, prediction: FeedPrediction?) {
        let date = FeedAlarm.fireDate(lastFeed: lastFeed, prediction: prediction)
        func allowed(_ date: Date) -> Bool {
            !Quiet.isQuiet(at: date) && Shifts.thisPhoneIsOn(for: baby, at: date)
        }
        alarmDate = date.flatMap { allowed($0) ? $0 : nil }
        reminder = prediction.flatMap { allowed($0.expectedAt) ? $0 : nil }
    }

    static func schedule(for baby: Baby, lastFeed: Date?, prediction: FeedPrediction?, now: Date = .now, force: Bool = false) {
        guard let id = baby.id else { return }
        let alerts = FeedAlerts(for: baby, lastFeed: lastFeed, prediction: prediction)
        Reminders.scheduleFeed(alerts.reminder, babyID: id, babyName: baby.displayName, now: now)
        FeedAlarm.reschedule(babyID: id, lastFeed: lastFeed, date: alerts.alarmDate, babyName: baby.displayName, now: now, force: force)
    }

    static func refreshAll(in context: NSManagedObjectContext, now: Date = .now, force: Bool = false) {
        guard let babies = try? context.fetch(Baby.request()) else { return }
        for baby in babies { refresh(for: baby, in: context, now: now, force: force) }
    }

    /// Older versions scheduled one anonymous alarm. Replace it once, carrying
    /// its prompt forward only when the original log can be identified.
    static func restore(in context: NSManagedObjectContext) {
        guard let babies = try? context.fetch(Baby.request()), !babies.isEmpty else { return }
        let legacy = FeedAlarm.State(babyID: nil)
        if let dismissed = legacy.pendingDismissal {
            let matches = babies.filter { Logbook.shared.lastFeed(for: $0, in: context)?.startedAt == legacy.armedFor }
            if matches.count == 1, let id = matches.first?.id {
                FeedAlarm.State(babyID: id).pendingDismissal = dismissed
            }
        }
        FeedAlarm.cancel(babyID: nil)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["next-feed"])
        for baby in babies { refresh(for: baby, in: context) }
    }

    static func remove(for id: UUID) {
        FeedAlarm.cancel(babyID: id)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Reminders.identifier(for: id)])
    }

    static func refresh(for baby: Baby, in context: NSManagedObjectContext, now: Date = .now, force: Bool = false) {
        let times = Logbook.shared.recentFeedTimes(for: baby, in: context)
        let prediction = Predictor.nextFeed(feedTimes: times, stage: baby.guideStage(on: now), now: now)
        schedule(for: baby, lastFeed: times.first, prediction: prediction, now: now, force: force)
    }
}

/// One pending feed notification per baby.
enum Reminders {
    static let feedKey = "feedReminders"
    static func identifier(for babyID: UUID) -> String { "next-feed." + babyID.uuidString }

    static var feedRemindersOn: Bool {
        get { Prefs.defaults.bool(forKey: feedKey) }
        set { Prefs.defaults.set(newValue, forKey: feedKey) }
    }

    static func scheduleFeed(_ prediction: FeedPrediction?, babyID: UUID, babyName: String, now: Date = .now) {
        let feedIdentifier = identifier(for: babyID)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [feedIdentifier])
        guard feedRemindersOn, let prediction, prediction.expectedAt > now.addingTimeInterval(60) else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(babyName) is probably getting hungry"
        content.body = "Last feed was \(Format.duration(prediction.interval)) ago, going by \(prediction.basis)."
        content.sound = .default
        content.threadIdentifier = "reminders"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: prediction.expectedAt.timeIntervalSince(now), repeats: false)
        center.add(UNNotificationRequest(identifier: feedIdentifier, content: content, trigger: trigger))
    }
}
