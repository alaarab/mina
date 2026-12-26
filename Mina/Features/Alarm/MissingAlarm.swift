import Foundation
import UserNotifications

/// Today says when iOS hasn't set an alarm there should be, to whoever looks. This
/// tells the parent who logged the feed on the Lock Screen and goes back to bed.
/// Only while there is no alarm: an ordinary night never shows it.
enum MissingAlarm {
    enum Step: Equatable { case tell(Date), takeBack, leave }

    /// `told` is the time the parent was last told about. Once she is due it stays,
    /// and says why nothing rang.
    static func step(for next: NextAlarm?, told: Date?, hasFeed: Bool = true) -> Step {
        if !hasFeed, told != nil { return .takeBack }
        guard let next else { return .leave }
        switch next {
        case .none(.past, _): return .leave
        case .none(.missing(let due), isAlarm: true): return due == told ? .leave : .tell(due)
        default: return told == nil ? .leave : .takeBack
        }
    }

    /// In a minute: the next thing saved may still get the alarm set, and iOS shows
    /// no notification over Mina itself, where Today says it.
    static func request(for baby: FeedAlerts.Outlook, due: Date, now: Date, quietUntil: Date?, isUnasked: Bool = false) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "No alarm for \(baby.babyName)'s next feed"
        content.body = (isUnasked ? "This iPhone hasn't been asked to allow Mina's alarms. Open Mina to allow them" : "iOS didn't set it. Open Mina to try again")
            + ", or set an alarm in the Clock app for \(Format.time(due))."
        content.sound = .default
        content.threadIdentifier = "reminders"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(60, quietUntil?.timeIntervalSince(now) ?? 0), repeats: false)
        return UNNotificationRequest(identifier: name(baby.babyID), content: content, trigger: trigger)
    }

    static func look(at babies: [FeedAlerts.Outlook], forgetting gone: [String], now: Date) async {
        // What iOS has just taken, not its list, which could lag behind.
        let held = babies.compactMap { FeedAlarmSlot(babyID: $0.babyID).alarmID }
        let center = UNUserNotificationCenter.current()
        func takeBack(_ id: String) {
            center.removePendingNotificationRequests(withIdentifiers: [name(id)])
            center.removeDeliveredNotifications(withIdentifiers: [name(id)])
            Prefs.defaults.removeObject(forKey: key(id))
        }
        for id in gone where Prefs.defaults.object(forKey: key(id)) != nil { takeBack(id) }
        for baby in babies {
            let next = NextAlarm.find(for: baby, held: held, pending: [], now: now)
            switch step(for: next, told: Prefs.defaults.object(forKey: key(baby.babyID)) as? Date, hasFeed: baby.alarm.feed != nil) {
            case .leave: break
            case .takeBack: takeBack(baby.babyID)
            case .tell(let due):
                let isUnasked = Prefs.defaults.bool(forKey: FeedAlarm.unaskedKey)
                do { try await center.add(request(for: baby, due: due, now: now, quietUntil: Quiet.end(now: now), isUnasked: isUnasked)) } catch { NSLog("missing alarm: \(error)") }
                // Before the parent has allowed notifications, iOS says yes and keeps none.
                if await Reminders.pending().contains(name(baby.babyID)) { Prefs.defaults.set(due, forKey: key(baby.babyID)) }
            }
        }
    }

    private static func name(_ babyID: String) -> String { "feed-alarm-missing.\(babyID)" }
    private static func key(_ babyID: String) -> String { "feedAlarmMissing.\(babyID)" }
}
