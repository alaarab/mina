import Foundation
import UserNotifications

extension UNUserNotificationCenter {
    /// Sets these, and takes back the others of `names`. What is set again is not
    /// removed first: iOS removes "asynchronously, on a secondary thread", so that
    /// could take the new one, while a new one takes the old one's place by itself.
    /// Should iOS refuse it, the old one still comes.
    func set(_ requests: [UNNotificationRequest], outOf names: [String]) {
        let old = Self.toRemove(names, setting: requests)
        if !old.isEmpty { removePendingNotificationRequests(withIdentifiers: old) }
        for request in requests { add(request) }
    }

    static func toRemove(_ names: [String], setting requests: [UNNotificationRequest]) -> [String] {
        names.filter { name in !requests.contains { $0.identifier == name } }
    }
}

/// One pending "feed is due" notification per baby. `FeedAlerts` remakes them
/// from the current predictions every time the log changes, on whichever phone
/// that happened, so there's never more than one for a baby and it's never stale.
enum Reminders {
    static let feedKey = "feedReminders"
    private static let feedIdentifier = "next-feed"   // on its own, from before each baby had one

    static var feedRemindersOn: Bool {
        get { Prefs.defaults.bool(forKey: feedKey) }
        set { Prefs.defaults.set(newValue, forKey: feedKey) }
    }

    /// iOS has notifications turned off for Mina, as of the last look.
    static let refusedKey = "notificationsRefused"
    static var areRefused: Bool { Prefs.defaults.bool(forKey: refusedKey) }

    static func noteWhetherRefused() async {
        let refused = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
        if refused != areRefused { Prefs.defaults.set(refused, forKey: refusedKey) }
    }

    static func scheduleFeeds(_ babies: [FeedAlerts.Outlook], forgetting gone: [String], now: Date = .now) async {
        for id in gone { Prefs.defaults.removeObject(forKey: "\(lastKey).\(id)") }
        let (requests, over) = Self.requests(for: babies, now: now)
        let center = UNUserNotificationCenter.current()
        if !over.isEmpty { center.removeDeliveredNotifications(withIdentifiers: over) }
        // Those that came stay in Notification Center, about a baby Mina no longer has.
        if !gone.isEmpty { center.removeDeliveredNotifications(withIdentifiers: gone.flatMap(every)) }
        center.removePendingNotificationRequests(withIdentifiers: unwanted(babies.map(\.babyID) + gone, besides: requests.map(\.identifier)))
        for request in requests {
            // Waited for: only then has iOS taken it, and Today reads next what iOS has.
            // Should the list lag behind all the same, Today says that there is none,
            // and a parent sets an alarm they didn't need.
            do { try await register(request) { try await center.add($0) } } catch {
                NSLog("feed reminder: \(error)")
                // The last one, for a feed that is over, mustn't pass for it.
                center.removePendingNotificationRequests(withIdentifiers: [request.identifier])
            }
        }
    }

    static func register(_ request: UNNotificationRequest, add: (UNNotificationRequest) async throws -> Void) async throws {
        do {
            try await add(request)
        } catch {
            // Only an accepted request can have rung by the next refresh.
            let id = request.identifier.dropFirst(feedIdentifier.count + 1)
            let key = "\(lastKey).\(id)"
            Prefs.defaults.removeObject(forKey: key)
            throw error
        }
    }

    /// Those to set, and by name those that have come and that she has been fed since.
    /// "Last feed was 3h ago" would be on the Lock Screen for whoever gets up next.
    static func requests(for babies: [FeedAlerts.Outlook], now: Date) -> (set: [UNNotificationRequest], over: [String]) {
        var set: [UNNotificationRequest] = [], over: [String] = []
        for baby in babies {
            let came = last(for: baby.babyID, now: now)
            if let request = feedRequest(for: baby, now: now) { set.append(request) }
            if came.isDismissed, let old = came.feed, let new = last(for: baby.babyID, now: now).feed, new > old { over.append("\(feedIdentifier).\(baby.babyID)") }
        }
        return (set, over)
    }

    /// A new one takes the place of the one with its name. Removing that first
    /// could take the new one: iOS removes "asynchronously, on a secondary thread".
    static func unwanted(_ babyIDs: [String], besides wanted: [String]) -> [String] {
        ([feedIdentifier] + babyIDs.map { "\(feedIdentifier).\($0)" }).filter { !wanted.contains($0) }
    }

    /// All that Mina reminds of for one baby, by name.
    static func every(for babyID: String) -> [String] {
        ["\(feedIdentifier).\(babyID)"] + CareSchedule.items.map { CareSchedule.identifier($0, babyID: babyID) }
    }

    /// The notifications iOS is going to show.
    static func pending() async -> Set<String> {
        Set(await UNUserNotificationCenter.current().pendingNotificationRequests().map(\.identifier))
    }

    /// The one last set for this baby, if it is still among them.
    static func scheduled(for babyID: String, among pending: Set<String>, now: Date = .now) -> (date: Date, turn: FeedAlarmPlan.Turn?)? {
        let last = last(for: babyID, now: now)
        guard last.isScheduled, let date = last.ringsAt, pending.contains("\(feedIdentifier).\(babyID)") else { return nil }
        return (date, last.turn)
    }

    // MARK: What was last set

    private static let lastKey = "feedReminder"

    /// Without it, a reminder that is due the moment the shift is handed over
    /// would come again with every change to the log, or not at all.
    private static func last(for babyID: String, now: Date) -> FeedAlarmPlan.Armed {
        let stored = Prefs.defaults.dictionary(forKey: "\(lastKey).\(babyID)") ?? [:]
        let date = stored["date"] as? Date
        let came = date.map { $0 <= now } ?? false
        // One that has come is like an alarm that was stopped: once is enough.
        return .init(feed: stored["feed"] as? Date, entry: stored["entry"] as? String, ringsAt: date, isScheduled: date != nil && !came, isBackup: stored["isBackup"] as? Bool ?? false,
                     turn: (stored["turn"] as? String).flatMap(FeedAlarmPlan.Turn.init(rawValue:)), hands: stored["hands"] as? String, isDismissed: came)
    }

    /// `kept` is the one that stays, for the feed as it was logged then.
    private static func remember(_ baby: FeedAlerts.Outlook, kept: FeedAlarmPlan.Armed? = nil, date: Date?, isBackup: Bool, turn: FeedAlarmPlan.Turn?) {
        var stored: [String: Any] = ["isBackup": isBackup]
        stored["feed"] = kept?.feed ?? baby.reminderNeed.feed
        stored["entry"] = kept?.entry ?? baby.reminderNeed.entry
        stored["date"] = date
        stored["turn"] = turn?.rawValue
        stored["hands"] = baby.reminderNeed.hands
        let key = "\(lastKey).\(baby.babyID)"
        if !NSDictionary(dictionary: Prefs.defaults.dictionary(forKey: key) ?? [:]).isEqual(to: stored) { Prefs.defaults.set(stored, forKey: key) }
    }

    // MARK: The next one

    /// By the alarm's own rules. For a feed due in the partner's shift it comes
    /// later: iCloud may not have reached their phone. An alarm on this phone
    /// backs up by itself.
    static func feedRequest(for baby: FeedAlerts.Outlook, alarmRings: Bool? = nil, now: Date = .now) -> UNNotificationRequest? {
        let last = last(for: baby.babyID, now: now)
        let turn = FeedAlarmPlan.turn(for: baby.reminderNeed, armed: last, now: now)
        let isBackup = turn?.isBackup ?? false
        let covered = alarmRings ?? FeedAlarmSlot(babyID: baby.babyID).covers(baby.reminderNeed)
        let isWanted = feedRemindersOn && baby.reminder != nil && !(isBackup && covered)
        switch isWanted ? FeedAlarmPlan.step(for: baby.reminderNeed, armed: last, now: now) : .clear {
        case .keep: remember(baby, kept: last, date: last.ringsAt, isBackup: last.isBackup, turn: turn)
        case .clear:
            let delivered = last.isDismissed && last.feed == baby.reminderNeed.feed
            remember(baby, date: delivered ? last.ringsAt : nil, isBackup: isBackup, turn: turn)
        case .arm(let date): remember(baby, date: date, isBackup: isBackup, turn: turn)
        }
        let next = self.last(for: baby.babyID, now: now)
        guard next.isScheduled, let date = next.ringsAt, let prediction = baby.reminder else { return nil }
        let content = UNMutableNotificationContent()
        content.title = "\(baby.babyName) is probably getting hungry"
        content.body = "Last feed was \(Format.duration(prediction.interval + date.timeIntervalSince(prediction.expectedAt))) ago, going by \(prediction.basis)."
        if next.isBackup {
            let partner = baby.reminderNeed.partner ?? ""
            content.title = "No feed logged for \(baby.babyName) yet"
            let whose = next.turn == .handedOff ? "You handed off" : "It\(baby.reminderNeed.nextTurn.map { $0 <= date } ?? false ? " was" : "'s") \(partner.isEmpty ? "your partner" : partner)'s shift"
            content.body = "\(whose), and she was probably due at \(Format.time(prediction.expectedAt)). This is a backup in case \(next.turn != .handedOff ? "their phone hasn't" : baby.hasManyPhones ? "the other phones haven't" : baby.unnamedOther.isEmpty ? "your partner's phone hasn't" : "the other phone hasn't") heard."
        }
        content.sound = .default
        content.threadIdentifier = "reminders"
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSince(now)), repeats: false)
        return UNNotificationRequest(identifier: "\(feedIdentifier).\(baby.babyID)", content: content, trigger: trigger)
    }
}
