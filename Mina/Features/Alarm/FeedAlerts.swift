import CoreData
import Foundation
import UIKit

/// Keeps this phone's feed alarm and feed reminder in step with the log.
///
/// Every trigger (a tap, Siri, a widget, the watch, the partner's entry, an
/// edit, a shift, quiet) asks for the same thing: read what is saved now and
/// make the alarm match. Nothing passes in a feed time of its own, so a screen
/// that hasn't redrawn in the background can't put an old alarm back.
enum FeedAlerts {
    private static let jobs = SerialTasks()
    private static let bursts = Throttle(interval: 1)
    private static var observers: [NSObjectProtocol] = []

    static func start() {
        guard observers.isEmpty else { return }
        for name in [Notification.Name.NSManagedObjectContextDidSave,           // edits, "I'm on", shifts
                     UIApplication.didBecomeActiveNotification,
                     UIApplication.significantTimeChangeNotification] {         // time zone, daylight saving
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                bursts.call { refresh() }
            })
        }
        jobs.enqueue {
            let context = PersistenceController.shared.newBackgroundContext()
            await context.perform {
                for baby in (try? context.fetch(Baby.request())) ?? [] {
                    do { try Shifts.repairOwners(for: baby, in: context) } catch { NSLog("shifts: \(error)") }
                }
            }
        }
        refresh()
    }

    /// `settingsChanged` is for the alarm's own settings: a new gap may ring
    /// again for a feed whose alarm was already stopped.
    static func refresh(settingsChanged: Bool = false) {
        jobs.enqueue { await reconcile(settingsChanged: settingsChanged) }
    }

    /// Waits for the work queued so far. An intent runs with the app in the
    /// background, and iOS may suspend it as soon as the intent returns: before
    /// that, the alarm has to have moved.
    static func settle() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            jobs.enqueue { done.resume() }
        }
    }

    // MARK: Reading

    struct Outlook {
        var babyID = ""
        var babyName = ""
        var alarm = FeedAlarmPlan.Need()
        var reminder: FeedPrediction?
        /// Whose shift the reminder comes due in, when this phone only backs up.
        var reminderPartner: String?
    }

    /// One for each baby on this phone, the one Today shows first. Nil when the
    /// log can't be read.
    static func outlooks(logbook: Logbook, in context: NSManagedObjectContext, now: Date = .now) -> [Outlook]? {
        guard let babies = try? context.fetch(Baby.request()) else { return nil }
        guard let shown = logbook.persistence.preferredBaby(from: babies) else { return logbook.persistence.loadError == nil ? [] : nil }
        return oneLogEach(babies, shown: shown, isShared: logbook.persistence.isShared)
            .compactMap { outlook(logbook: logbook, in: context, for: $0, now: now) }
    }

    /// Whoever kept their own log after accepting the partner's has her twice,
    /// under one name. That is one hungry baby, not twins: the log Today shows
    /// counts, else the shared one.
    static func oneLogEach(_ babies: [Baby], shown: Baby, isShared: (Baby) -> Bool) -> [Baby] {
        let others = babies.filter { $0 != shown }
        var kept = [shown]
        for baby in others.filter(isShared) + others.filter({ !isShared($0) }) {
            let isSecondLog = kept.contains { isShared($0) != isShared(baby) && $0.displayName.lowercased() == baby.displayName.lowercased() }
            if !isSecondLog { kept.append(baby) }
        }
        return kept
    }

    /// For the baby Today shows unless told otherwise. A bottle for the other
    /// twin says nothing about this one. Nil when the log can't be read.
    static func outlook(logbook: Logbook, in context: NSManagedObjectContext, for chosen: Baby? = nil, now: Date = .now) -> Outlook? {
        guard let babies = try? context.fetch(Baby.request()) else { return nil }
        var outlook = Outlook()
        guard let baby = chosen ?? logbook.persistence.preferredBaby(from: babies) else {
            // Launched before the first unlock after a restart, the log can't be
            // opened and reads as empty. That is not "no alarm wanted".
            return logbook.persistence.loadError == nil ? outlook : nil
        }
        let feeds = logbook.recentFeedTimes(for: baby, in: context)
        let prediction = Predictor.nextFeed(feedTimes: feeds, stage: baby.guideStage(on: now), now: now)
        outlook.babyID = baby.id?.uuidString ?? ""
        outlook.babyName = baby.displayName
        outlook.alarm.feed = feeds.first
        outlook.alarm.quietNow = Quiet.isQuiet(at: now)
        let backup = FeedAlarmPlan.Backup(takenOver: baby.onDutyDeviceID != nil, onDutyNow: Shifts.thisPhoneIsOn(for: baby, at: now),
                                          onDutyWhenFed: feeds.first.map { Shifts.thisPhoneIsOn(for: baby, at: $0) } ?? false)
        // Once a guess is spent Today stops making it, but an alarm already set
        // by it still has to ring: late beats never. So this asks for the guess
        // as it stood at the feed.
        let guess = feeds.first.flatMap { Predictor.nextFeed(feedTimes: feeds, stage: baby.guideStage(on: now), now: $0) }
        if FeedAlarm.isOn, let due = FeedAlarm.fireDate(lastFeed: feeds.first, prediction: guess) {
            outlook.alarm.due = due
            outlook.alarm.onDutyThen = Shifts.thisPhoneIsOn(for: baby, at: due)
            outlook.alarm.onDutyNow = Shifts.thisPhoneIsOn(for: baby, at: now)
            outlook.alarm.quietThen = Quiet.isQuiet(at: due)
            outlook.alarm.isAttended = logbook.lastFeed(for: baby, in: context)?.isFromPartner == false
            if !outlook.alarm.onDutyThen {
                outlook.alarm.partner = Shifts.onDutyLabel(for: baby, at: due) ?? ""
                outlook.alarm.quietThen = Quiet.isQuiet(at: due.addingTimeInterval(FeedAlarmPlan.backupDelay))
                outlook.alarm.backup = backup
            }
        }
        if let prediction {
            let isMine = Shifts.thisPhoneIsOn(for: baby, at: prediction.expectedAt)
            if isMine || backup == .wanted { outlook.reminder = prediction }
            if !isMine { outlook.reminderPartner = Shifts.onDutyLabel(for: baby, at: prediction.expectedAt) ?? "" }
        }
        return outlook
    }

    private static func reconcile(settingsChanged: Bool) async {
        // Every save asks for this, a test's too. The app's own log is empty
        // then, and it would clear the alarms the test had just set.
        #if DEBUG
        guard NSClassFromString("XCTestCase") == nil else { return }
        #endif
        let now = Date.now
        let context = PersistenceController.shared.newBackgroundContext()
        guard var babies = await context.perform({ outlooks(logbook: .shared, in: context, now: now) }) else { return }
        if await MainActor.run(body: { UIApplication.shared.applicationState == .active }) {
            for index in babies.indices { babies[index].alarm.isAttended = true }
        }
        let gone = FeedAlarmSlot.known.filter { id in !babies.contains { $0.babyID == id } }
        await FeedAlarm.update(for: babies, forgetting: gone, settingsChanged: settingsChanged, now: now)
        // After the alarm: a reminder backs up only where no alarm does.
        Reminders.scheduleFeeds(babies, forgetting: gone, now: now)
        FeedAlarmSlot.known = babies.map(\.babyID)
    }
}
