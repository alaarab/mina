import CloudKit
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
                     Notification.Name.NSSystemTimeZoneDidChange,               // after a flight
                     UIApplication.significantTimeChangeNotification] {         // midnight, daylight saving
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                bursts.call { refresh() }
            })
        }
        jobs.enqueue {
            let context = PersistenceController.shared.newBackgroundContext()
            await context.perform {
                for baby in (try? context.fetch(Baby.request())) ?? [] {
                    do { try Shifts.repairOwners(for: baby, in: context) } catch { NSLog("shifts: \(error)") }
                    do { try baby.settleBirthday(in: context, isShared: PersistenceController.shared.isShared(baby)) } catch { NSLog("birthday: \(error)") }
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
        /// With more than two phones there is no "your partner" to name.
        var hasManyPhones = false
        /// False with the switch off for her: see `wants`.
        var isWanted = true
        var alarm = FeedAlarmPlan.Need()
        var reminder: FeedPrediction?
        /// The same questions as for the alarm, at the predicted time.
        var reminderNeed = FeedAlarmPlan.Need()

        /// Empty reads as "your partner".
        var unnamedOther = ""
    }

    /// One for each baby on this phone, the one Today shows first. Nil when the
    /// log can't be read.
    static func outlooks(logbook: Logbook, in context: NSManagedObjectContext, now: Date = .now, logOpened: Bool? = nil, hasPartner: (Baby) -> Bool = { _ in false }) -> [Outlook]? {
        let opened = logOpened ?? (logbook.persistence.loadError == nil)
        guard let babies = try? context.fetch(Baby.request()) else { return nil }
        guard let shown = logbook.persistence.preferredBaby(from: babies) else { return opened ? [] : nil }
        let children = oneLogEach(babies, shown: shown, isShared: logbook.persistence.isShared)
        let outlooks = children.map { outlook(logbook: logbook, in: context, for: $0, isWanted: wants($0, among: children, now: now, logOpened: opened), now: now, hasPartner: hasPartner) }
        // One that can't be read isn't one that is gone.
        return outlooks.contains { $0 == nil } ? nil : outlooks.compactMap { $0 }
    }

    /// Whether this phone rings and reminds for her: what Settings says, else yes.
    /// Except for a child past her first birthday, with one here who isn't. The
    /// alarm is on for the baby then, and rang for the other one as well, three
    /// hours after her bedtime milk, every night. `babies` is each child once: with
    /// only one in the complete log, Settings has no switch for her.
    static func wants(_ baby: Baby, among babies: [Baby], now: Date = .now, calendar: Calendar = .current, logOpened: Bool = PersistenceController.shared.loadError == nil) -> Bool {
        guard babies.count > 1 || !logOpened else { return true }
        if let id = baby.id?.uuidString {
            if let choice = Prefs.feedAlertChoices[id] { return choice }
            if !logOpened, let wanted = FeedAlarmSlot.lastWanted[id] { return wanted }
        }
        func isPastOne(_ child: Baby) -> Bool? {
            child.birthDate.flatMap { calendar.date(byAdding: .year, value: 1, to: $0) }.map { $0 <= now }
        }
        return isPastOne(baby) != true || !babies.contains { isPastOne($0) == false }
    }

    /// Those to ask `wants` about, with this one on screen.
    static func children(shown baby: Baby, logbook: Logbook = .shared, in context: NSManagedObjectContext) -> [Baby] {
        oneLogEach((try? context.fetch(Baby.request())) ?? [], shown: baby, isShared: logbook.persistence.isShared)
    }

    /// The switch can be on for the others and off for her. Whether it was.
    @discardableResult
    static func turnOnForHer(_ baby: Baby, in context: NSManagedObjectContext, logbook: Logbook = .shared, now: Date = .now) -> Bool {
        guard let id = baby.id?.uuidString, !wants(baby, among: children(shown: baby, logbook: logbook, in: context), now: now, logOpened: logbook.persistence.loadError == nil) else { return false }
        Prefs.feedAlertChoices[id] = true
        return true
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
    /// `hasPartner` is what the share says; the log can show it as well.
    static func outlook(logbook: Logbook, in context: NSManagedObjectContext, for chosen: Baby? = nil, isWanted: Bool = true, now: Date = .now,
                        hasPartner: (Baby) -> Bool = { _ in false }) -> Outlook? {
        guard let babies = try? context.fetch(Baby.request()) else { return nil }
        var outlook = Outlook()
        guard let baby = chosen ?? logbook.persistence.preferredBaby(from: babies) else {
            // Launched before the first unlock after a restart, the log can't be
            // opened and reads as empty. That is not "no alarm wanted".
            return logbook.persistence.loadError == nil ? outlook : nil
        }
        // Fetched here, where a failure is told from a baby who hasn't been fed.
        guard var recent = try? logbook.recentFeeds(for: baby, now: now, in: context) else { return nil }
        // A clock set back can put every feed beyond the cutoff. Keep the alerts
        // based on those entries until there is a feed by the corrected clock.
        if recent.isEmpty {
            guard let unfiltered = try? logbook.recentFeeds(for: baby, now: nil, in: context) else { return nil }
            recent = unfiltered
        }
        let feeds = recent.compactMap(\.startedAt)
        let isUnder = logbook.isUnderBirthWeight(baby, now: now, in: context)
        let stage = baby.guideStage(on: now)
        let prediction = Predictor.nextFeed(feedTimes: feeds, stage: stage, isUnderBirthWeight: isUnder, now: now)
        outlook.babyID = baby.id?.uuidString ?? ""
        outlook.babyName = baby.displayName
        outlook.hasManyPhones = baby.hasManyPhones
        outlook.unnamedOther = baby.unnamedOther == "your partner" ? "" : baby.unnamedOther
        outlook.isWanted = isWanted
        outlook.alarm.feed = feeds.first
        outlook.alarm.entry = recent.first?.id?.uuidString
        outlook.alarm.hands = Shifts.hands(for: baby)
        outlook.alarm.isPartnersByHand = baby.onDutyDeviceID != nil && !Shifts.tookOver(baby)
        let onDutyNow = Shifts.thisPhoneIsOn(for: baby, at: now)
        let loggedHere = recent.first?.isFromPartner == false
        let loggedAt = recent.first?.createdAt ?? feeds.first ?? .distantPast
        // "I'm on" was tapped phone in hand, so that phone knew of what was logged
        // by then. What came later may never have reached it.
        let backup = FeedAlarmPlan.Backup(takenOverSince: baby.onDutyDeviceID != nil && loggedAt <= baby.onDutySince ?? .distantFuture,
                                          loggedHere: loggedHere, onDutyNow: onDutyNow,
                                          onDutyWhenFed: feeds.first.map { Shifts.thisPhoneIsOn(for: baby, at: $0) } ?? false)
        let unnamed = outlook.unnamedOther
        // The other phone may not have received the latest weight or feeds.
        let longestGap = max(FeedAlarm.longestGap, Predictor.longestGap(stage: stage, isUnderBirthWeight: false))
        func ask(_ need: inout FeedAlarmPlan.Need, due: Date) {
            need.due = due
            need.onDutyThen = Shifts.thisPhoneIsOn(for: baby, at: due)
            need.onDutyNow = onDutyNow
            need.isAttended = loggedHere && now.timeIntervalSince(loggedAt) < FeedAlarmPlan.stillUp
            let name = Shifts.onDutyName(for: baby, at: due)
            need.isAnyones = name == nil
            need.isAnyonesNow = Shifts.onDutyName(for: baby, at: now) == nil
            // It only matters once the alarm has rung, and costs a search. A
            // corrected time can lie ahead again.
            if need.isAnyones || need.isAnyonesNow, due.timeIntervalSince(now) < FeedAlarmPlan.oneMeal {
                need.hasPartner = logbook.persistence.isShared(baby) || hasPartner(baby) || Shifts.hasPartner(for: baby, in: context, now: now)
            }
            guard !need.onDutyThen else { return }
            need.partner = name.flatMap { $0.isEmpty ? nil : $0 } ?? unnamed
            need.backup = backup
            if let feed = feeds.first, let next = Shifts.nextTurn(for: baby, from: due), next.timeIntervalSince(feed) <= longestGap { need.nextTurn = next }
        }
        outlook.reminderNeed = outlook.alarm
        // Once a guess is spent Today stops making it, but an alarm already set
        // by it still has to ring: late beats never. So this asks for the guess
        // as it stood at the feed.
        let guess = feeds.first.flatMap { Predictor.nextFeed(feedTimes: feeds, stage: stage, isUnderBirthWeight: isUnder, now: $0) }
        if isWanted, FeedAlarm.isOn, let due = FeedAlarm.fireDate(lastFeed: feeds.first, prediction: guess) {
            ask(&outlook.alarm, due: due)
        }
        if isWanted, let prediction {
            outlook.reminder = prediction
            ask(&outlook.reminderNeed, due: prediction.expectedAt)
        }
        return outlook
    }

    /// Whether the parent this log was shared with is on it. They may not have
    /// logged anything yet.
    private static func partnerAccepted(_ baby: Baby) -> Bool {
        let share = (try? PersistenceController.shared.container.fetchShares(matching: [baby.objectID]))?[baby.objectID]
        return share?.participants.contains { $0.role != .owner && $0.acceptanceStatus == .accepted } ?? false
    }

    /// This parent too, and nobody who hasn't accepted.
    private static func peopleOnShare(_ baby: Baby) -> Int {
        let share = (try? PersistenceController.shared.container.fetchShares(matching: [baby.objectID]))?[baby.objectID]
        return share?.participants.filter { $0.role == .owner || $0.acceptanceStatus == .accepted }.count ?? 1
    }

    private static func reconcile(settingsChanged: Bool) async {
        // Every save asks for this, a test's too. The app's own log is empty
        // then, and it would clear the alarms the test had just set.
        #if DEBUG
        guard NSClassFromString("XCTestCase") == nil else { return }
        #endif
        let now = Date.now
        // Asked before reading: a store that opens in between is read next time.
        let logOpened = PersistenceController.shared.loadError == nil
        let context = PersistenceController.shared.newBackgroundContext()
        let isHere = await MainActor.run { OwnLog.isHere() }
        guard var babies = await context.perform({ () -> [Outlook]? in
            SharingEnded.check(in: context, isHere: isHere)
            let all = (try? context.fetch(Baby.request())) ?? []
            TimesHere.look(now: now)
            WhileOff.look(at: all, isViewOnly: PersistenceController.shared.isViewOnly, now: now)
            Prefs.manyPhones = all.filter { Shifts.areManyPhones(for: $0, people: peopleOnShare($0), in: context, now: now) }.compactMap(\.id?.uuidString)
            return outlooks(logbook: .shared, in: context, now: now, logOpened: logOpened, hasPartner: partnerAccepted)
        }) else { return }
        let isOpen = await MainActor.run { UIApplication.shared.applicationState == .active }
        if isOpen {
            WhileOff.opened(at: now)
            for index in babies.indices {
                babies[index].alarm.isAttended = true
                babies[index].reminderNeed.isAttended = true
            }
        }
        let gone = FeedAlarmSlot.gone(from: babies, logOpened: logOpened)
        await FeedAlarm.update(for: babies, forgetting: gone, isOpen: isOpen, settingsChanged: settingsChanged, logOpened: logOpened, now: now)
        await MissingAlarm.look(at: babies, forgetting: gone, now: now)
        await Reminders.noteWhetherRefused()
        // After the alarm: a reminder backs up only where no alarm does.
        await Reminders.scheduleFeeds(babies, forgetting: gone, now: now)
        FeedAlarmSlot.remember(babies, logOpened: logOpened)
        await NextAlarms.look(at: babies)
    }
}
