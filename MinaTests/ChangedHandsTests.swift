import CoreData
import UserNotifications
import XCTest
@testable import Mina

/// "I'm on" and "Hand off" move a feed from one parent's phone to the other's,
/// also after it was due. Sam is on from 9 PM to 2 AM and Kim until 7, and she
/// was fed at 12:30, for 3:30.
@MainActor
final class ChangedHandsTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var alarms: [UUID: Date] = [:]
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() async throws {
        clear()
        FeedAlarm.isOn = true
        FeedAlarm.gapMinutes = 180
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: at(0, 0).addingTimeInterval(-20 * 86_400), in: context)
    }

    override func tearDown() async throws {
        clear()
        alarms = [:]
        baby = nil
        logbook = nil
    }

    private func clear() {
        for key in Prefs.defaults.dictionaryRepresentation().keys where key.hasPrefix("feedAlarm") || key.hasPrefix("feedReminder") { Prefs.defaults.removeObject(forKey: key) }
        for key in [Prefs.nameKey, Prefs.selectedBabyKey] { Prefs.defaults.removeObject(forKey: key) }
    }

    private func at(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    // MARK: One phone

    private enum Phone { case sams, kims }

    private func tonight(on phone: Phone) throws {
        Prefs.defaults.set(phone == .sams ? "Sam" : "Kim", forKey: Prefs.nameKey)
        baby.shiftsJSON = String(data: try JSONEncoder().encode([
            ShiftBlock(name: "Sam", deviceID: phone == .sams ? Prefs.deviceID : "sams-phone", startMinute: 21 * 60, endMinute: 2 * 60),
            ShiftBlock(name: "Kim", deviceID: phone == .kims ? Prefs.deviceID : "kims-phone", startMinute: 2 * 60, endMinute: 7 * 60),
        ]), encoding: .utf8)
        try context.save()
    }

    private func bottle(_ fed: Date, logged: Date? = nil, on device: String = Prefs.deviceID) throws {
        let entry = try logbook.add(EntryDraft(kind: .bottle, startedAt: fed), to: baby, in: context)
        entry.deviceID = device
        if device != Prefs.deviceID { entry.loggedBy = nil }
        entry.createdAt = logged ?? fed
        try context.save()
    }

    private func imOn(_ name: String?, on device: String? = nil, since: Date? = nil) throws {
        baby.onDutyName = name
        baby.onDutyDeviceID = name == nil ? nil : device
        baby.onDutySince = since
        try context.save()
    }

    private var system: AlarmSystem {
        AlarmSystem(held: { Array(self.alarms.keys) }, cancel: { self.alarms[$0] = nil }, schedule: { id, date, _ in
            self.alarms[id] = date
            return true
        })
    }
    private var slot: FeedAlarmSlot { FeedAlarmSlot(babyID: baby.id!.uuidString) }

    @discardableResult
    private func refresh(_ now: Date, onScreen: Bool = false) async throws -> [Date] {
        var babies = try XCTUnwrap(FeedAlerts.outlooks(logbook: logbook, in: context, now: now))
        if onScreen { for index in babies.indices { babies[index].alarm.isAttended = true } }
        await FeedAlarmSlot.sync(babies, forgetting: [], with: system, settingsChanged: false, now: now)
        FeedAlarmSlot.remember(babies, logOpened: true)
        return alarms.values.sorted()
    }

    // MARK: Whether the partner's phone knew

    func testATapOnImOnCoversWhatWasLoggedByThen() async throws {
        try tonight(on: .sams)
        try bottle(at(0, 30))
        try imOn("Kim", on: "kims-phone", since: at(1, 0))
        let known = try await refresh(at(1, 1))
        XCTAssertEqual(known, [], "Kim had the phone in hand")

        // Given before the tap, written down after it.
        try bottle(at(0, 50), logged: at(1, 10))
        let later = try await refresh(at(1, 11))
        XCTAssertEqual(later, [at(4, 20)])

        try bottle(at(1, 20), on: "kims-phone")
        let hers = try await refresh(at(1, 21))
        XCTAssertEqual(hers, [], "her phone knows of what was logged on it")
    }

    // MARK: Handed over after it rang

    func testAHandedOverFeedRingsOnceAndNotForAParentWhoIsUp() async throws {
        try tonight(on: .kims)
        try bottle(at(0, 30), on: "sams-phone")
        try imOn("Sam", on: "sams-phone", since: at(0, 0))
        let before = try await refresh(at(0, 41))
        XCTAssertEqual(before, [])
        try imOn(nil)
        let handed = try await refresh(at(3, 33))
        XCTAssertEqual(handed, [at(3, 35)])
        let again = try await refresh(at(3, 34))
        XCTAssertEqual(again, [at(3, 35)], "a refresh doesn't put it off")
        slot.stop(with: system, now: at(3, 36))
        for now in [at(3, 37), at(4, 10)] {
            let stopped = try await refresh(now)
            XCTAssertEqual(stopped, [], "once is enough")
        }

        // With Mina open, Today says it.
        try bottle(at(0, 35), on: "sams-phone")
        try imOn("Sam", on: "sams-phone", since: at(0, 0))
        try await refresh(at(3, 38))
        try imOn(nil)
        let open = try await refresh(at(3, 39), onScreen: true)
        XCTAssertEqual(open, [])
        let closed = try await refresh(at(3, 50))
        XCTAssertEqual(closed, [], "nor once it's closed again")
    }

    func testAFeedKimLoggedHoursAgoDoesNotMeanSheIsUpNow() async throws {
        try tonight(on: .kims)
        try imOn("Sam", on: "sams-phone", since: at(0, 0))
        try bottle(at(0, 30))
        let backup = try await refresh(at(0, 31))
        XCTAssertEqual(backup, [at(4, 0)], "Sam's phone may not have heard of it")
        try imOn(nil)
        let handed = try await refresh(at(3, 33))
        XCTAssertEqual(handed, [at(3, 35)], "sooner than the backup")
    }

    /// Sam stopped it and handed over, and Kim's phone never hears.
    func testHandingOverAStoppedAlarmLeavesABackupHere() async throws {
        try tonight(on: .sams)
        try imOn("Sam", on: Prefs.deviceID, since: at(0, 0))
        try bottle(at(0, 30))
        let mine = try await refresh(at(0, 31))
        XCTAssertEqual(mine, [at(3, 30)])
        slot.stop(with: system, now: at(3, 31))
        let stopped = try await refresh(at(3, 31), onScreen: true)
        XCTAssertEqual(stopped, [])
        try imOn(nil)
        for now in [at(3, 32), at(3, 50)] {
            let backup = try await refresh(now, onScreen: true)
            XCTAssertEqual(backup, [at(4, 0)])
        }
        slot.stop(with: system, now: at(4, 1))
        for now in [at(4, 2), at(4, 20)] {
            let done = try await refresh(now)
            XCTAssertEqual(done, [], "stopped for good")
        }
    }

    func testAShiftHandedBackUnfedRingsAgain() async throws {
        try tonight(on: .kims)
        try bottle(at(0, 30), on: "sams-phone")
        try await refresh(at(0, 41))
        slot.stop(with: system, now: at(3, 31))
        try imOn("Sam", on: "sams-phone", since: at(3, 35))
        let hers = try await refresh(at(3, 36))
        XCTAssertEqual(hers, [])
        try imOn(nil)
        let back = try await refresh(at(3, 45))
        XCTAssertEqual(back, [at(3, 47)])
    }

    func testABackupSurvivesAPauseThatIsEndedEarly() async throws {
        Prefs.defaults.set("Sam", forKey: Prefs.nameKey)
        defer { Quiet.until = nil }
        for scheduled in [true, false] {
            if scheduled { try tonight(on: .sams) } else { baby.shiftsJSON = nil }
            try bottle(at(21, 30).addingTimeInterval(-86_400), on: "kims-phone")
            try bottle(at(0, 30))
            try imOn("Sam", on: Prefs.deviceID, since: at(0, 0))
            try await refresh(at(0, 31))
            slot.stop(with: system, now: at(3, 31))
            try imOn(nil)
            let handedOff = try await refresh(at(3, 32))
            XCTAssertEqual(handedOff, [at(4, 0)])
            Quiet.until = at(4, 40)
            let paused = try await refresh(at(3, 40))
            XCTAssertEqual(paused, [])
            Quiet.until = nil
            let resumed = try await refresh(at(3, 45))
            XCTAssertEqual(resumed, [at(4, 0)], scheduled ? "a schedule" : "no schedule")
            slot.stop(with: system, now: at(4, 1))
            for entry in try context.fetch(LogEntry.request()) { context.delete(entry) }
            try await refresh(at(4, 2))
        }
    }

    /// Heard of as the phone wakes up at 7: it was due while this phone was quiet.
    func testTheEndOfQuietRingsForNothingThatWasDueInIt() async throws {
        try tonight(on: .kims)
        defer { for key in [Quiet.hoursOnKey, Quiet.hoursStartKey, Quiet.hoursEndKey] { Prefs.defaults.removeObject(forKey: key) } }
        Quiet.hoursOn = true
        Quiet.hoursStart = 22 * 60
        Quiet.hoursEnd = 6 * 60
        try bottle(at(2, 30), on: "sams-phone")
        let heard = try await refresh(at(6, 5))
        XCTAssertEqual(heard, [])
        try bottle(at(3, 2), on: "sams-phone")
        let later = try await refresh(at(6, 6))
        XCTAssertEqual(later, [at(6, 8)], "due at 6:02")
    }

    func testAnAlarmIOSTurnsDownIsTriedAgain() async throws {
        try tonight(on: .kims)
        try bottle(at(0, 30), on: "sams-phone")
        let babies = try XCTUnwrap(FeedAlerts.outlooks(logbook: logbook, in: context, now: at(3, 33)))
        var refusing = system
        refusing.schedule = { _, _, _ in false }
        await FeedAlarmSlot.sync(babies, forgetting: [], with: refusing, settingsChanged: false, now: at(3, 33))
        XCTAssertEqual(alarms, [:])
        let again = try await refresh(at(3, 40))
        XCTAssertEqual(again, [at(3, 42)])
    }

    /// Whom the log was shared with may not have logged anything yet.
    func testAPartnerWhoOnlyAcceptedTheShareCounts() throws {
        try bottle(at(0, 30))
        func need(accepted: Bool, _ now: Date) throws -> FeedAlarmPlan.Need {
            try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: now, hasPartner: { _ in accepted })).alarm
        }
        let stopped = FeedAlarmPlan.Armed(feed: at(0, 30), ringsAt: at(3, 30), turn: .mine, isDismissed: true)
        XCTAssertEqual(FeedAlarmPlan.step(for: try need(accepted: true, at(3, 32)), armed: stopped, now: at(3, 32)), .arm(at(4, 0)))
        XCTAssertEqual(FeedAlarmPlan.step(for: try need(accepted: false, at(3, 32)), armed: stopped, now: at(3, 32)), .keep)
    }

    // MARK: One parent, two phones

    func testImOnCountsOnEveryPhoneOfThatParentUntilItIsHandedOff() throws {
        try tonight(on: .kims)
        try imOn("Kim ", on: "kims-old-phone", since: at(0, 0))
        try bottle(at(0, 30), on: "sams-phone")
        let need = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: at(0, 41))).alarm
        XCTAssertEqual(FeedAlarmPlan.step(for: need, armed: .init(), now: at(0, 41)), .arm(at(3, 30)), "on time, not Sam's backup")
        XCTAssertEqual(Shifts.nextTurn(for: baby, from: at(0, 41)), at(0, 41))
        XCTAssertTrue(Shifts.tookOver(baby), "Today offers Hand off, not I'm on")

        try Shifts.handOff(baby, in: context, checking: { _ in })
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby, at: at(1, 0)), "handed off on this one: Sam's block")
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(3, 0)))

        try imOn("Sam", on: "sams-phone", since: at(2, 30))
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby, at: at(3, 0)))
        // A phone without a name can only go by its own id.
        Prefs.defaults.removeObject(forKey: Prefs.nameKey)
        try imOn("Me", on: "another-phone", since: at(2, 30))
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby, at: at(3, 0)))
    }

    // MARK: Part of the log can't be opened

    func testTheOnlyVisibleChildCanStillBeTurnedOff() throws {
        try bottle(at(0, 30))
        let before = Prefs.feedAlertChoices
        defer { Prefs.feedAlertChoices = before }
        Prefs.feedAlertChoices = [baby.id!.uuidString: false]
        let partial = try XCTUnwrap(FeedAlerts.outlooks(logbook: logbook, in: context, now: at(0, 31), logOpened: false)?.first)
        XCTAssertFalse(partial.isWanted)
        XCTAssertNil(partial.alarm.due)
        XCTAssertNil(partial.reminder)
        XCTAssertEqual(FeedAlerts.outlooks(logbook: logbook, in: context, now: at(0, 31), logOpened: true)?.first?.alarm.due, at(3, 30))
    }

    func testALogThatCannotBeReadKeepsItsAlarm() async throws {
        let olivia = try logbook.createBaby(name: "Olivia", birthDate: at(0, 0), in: context)
        try bottle(at(0, 30))
        try logbook.add(EntryDraft(kind: .bottle, startedAt: at(0, 0)), to: olivia, in: context)
        try await refresh(at(0, 31))
        XCTAssertEqual(alarms.values.sorted(), [at(3, 0), at(3, 30)])

        // The shared log, Olivia's, doesn't open; Mina is fed meanwhile.
        try bottle(at(1, 0))
        func update(logOpened: Bool, now: Date) async throws {
            let babies = try XCTUnwrap(FeedAlerts.outlooks(logbook: logbook, in: context, now: now)).filter { $0.babyName == "Mina" }
            let gone = FeedAlarmSlot.gone(from: babies, logOpened: logOpened)
            await FeedAlarmSlot.sync(babies, forgetting: gone, with: system, settingsChanged: false, logOpened: logOpened, now: now)
            FeedAlarmSlot.remember(babies, logOpened: logOpened)
        }
        try await update(logOpened: false, now: at(1, 1))
        try await update(logOpened: false, now: at(1, 2))
        XCTAssertEqual(alarms.values.sorted(), [at(3, 0), at(4, 0)], "Olivia's stays, Mina's moves")
        XCTAssertEqual(Set(FeedAlarmSlot.known), [baby.id!.uuidString, olivia.id!.uuidString])

        try await update(logOpened: true, now: at(1, 3))
        XCTAssertEqual(alarms.values.sorted(), [at(4, 0)], "with all of it open, hers is gone")
        XCTAssertEqual(FeedAlarmSlot.known, [baby.id!.uuidString])
    }

    /// Updated from 1.1.1, which knew of one alarm and not whose it was.
    func testAnAlarmFromBeforeTheUpdateWaitsForTheWholeLog() async throws {
        let old = UUID()
        alarms = [old: at(3, 0)]
        Prefs.defaults.set(old.uuidString, forKey: "feedAlarmID")
        Prefs.defaults.set(at(0, 0), forKey: "feedAlarmArmedForFeed")
        let babies = try XCTUnwrap(FeedAlerts.outlooks(logbook: logbook, in: context, now: at(0, 31)))
        await FeedAlarmSlot.sync(babies, forgetting: [], with: system, settingsChanged: false, logOpened: false, now: at(0, 31))
        XCTAssertEqual(alarms, [old: at(3, 0)])
        XCTAssertEqual(Prefs.defaults.string(forKey: "feedAlarmID"), old.uuidString)
    }

    /// 1.1.1 wrote down that an alarm was stopped, but not when it had rung.
    func testAnAlarmStoppedBeforeTheUpdateLetsTheNextFeedRing() async throws {
        try bottle(at(0, 30))
        Prefs.defaults.set(at(0, 30), forKey: "feedAlarmArmedForFeed")
        Prefs.defaults.set(at(3, 31), forKey: "feedAlarmDismissedAt")
        let stopped = try await refresh(at(3, 32))
        XCTAssertEqual(stopped, [])
        try bottle(at(3, 40))
        let next = try await refresh(at(3, 45))
        XCTAssertEqual(next, [at(6, 40)])
    }

    // MARK: Phones with only the reminder

    private func request(_ now: Date) throws -> UNNotificationRequest? {
        Prefs.defaults.set(true, forKey: Reminders.feedKey)
        let outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: now))
        return Reminders.feedRequest(for: outlook, alarmRings: false, now: now)
    }

    /// When the one this phone would have pending comes.
    private func reminder(_ now: Date) throws -> Date? {
        try (request(now)?.trigger as? UNTimeIntervalNotificationTrigger).map { now.addingTimeInterval($0.timeInterval) }
    }

    /// A steady three hours, up to 9:30 PM.
    private func rhythm() throws { for hours in [12.0, 9, 6, 3] { try bottle(at(0, 30).addingTimeInterval(-hours * 3600), on: "sams-phone") } }

    func testTheReminderBacksUpWhatWasLoggedHereInThePartnersShift() throws {
        try tonight(on: .sams)
        try rhythm()
        try bottle(at(2, 30), on: "kims-phone")
        XCTAssertNil(try reminder(at(2, 31)), "her phone knows of it")
        try bottle(at(2, 35), logged: at(2, 45))
        let due = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: at(2, 45))?.reminder?.expectedAt)
        XCTAssertEqual(try reminder(at(2, 45)), due.addingTimeInterval(FeedAlarmPlan.backupDelay))
        XCTAssertEqual(try reminder(at(2, 50)), due.addingTimeInterval(FeedAlarmPlan.backupDelay))
    }

    func testTheReminderBacksUpAFeedLoggedSinceThePartnerSaidImOn() throws {
        try tonight(on: .sams)
        try rhythm()
        try imOn("Kim", on: "kims-phone", since: at(0, 0))
        try bottle(at(0, 30), logged: at(0, 40))
        XCTAssertEqual(try reminder(at(0, 41)), at(4, 0))
        try imOn("Kim", on: "kims-phone", since: at(1, 0))
        XCTAssertNil(try reminder(at(1, 1)), "tapped again, phone in hand")
    }

    func testTheReminderComesOnceWhenAFeedAlreadyDueIsHandedOver() throws {
        try tonight(on: .kims)
        try rhythm()
        try imOn("Sam", on: "sams-phone", since: at(0, 0))
        try bottle(at(0, 30), on: "sams-phone")
        XCTAssertNil(try reminder(at(0, 41)))
        try imOn(nil)
        let content = try XCTUnwrap(request(at(3, 33))).content
        XCTAssertEqual(content.title, "Mina is probably getting hungry")
        XCTAssertTrue(content.body.contains("3h 5m ago"), content.body)
        XCTAssertEqual(try reminder(at(3, 34)), at(3, 35))
        XCTAssertNil(try reminder(at(3, 36)))
        XCTAssertNil(try reminder(at(3, 50)), "once is enough")
    }

    func testTheReminderFollowsAParentToANewPhone() throws {
        try tonight(on: .kims)
        try rhythm()
        try imOn("Kim", on: "kims-old-phone", since: at(0, 0))
        try bottle(at(0, 30), on: "sams-phone")
        XCTAssertEqual(try reminder(at(0, 41)), at(3, 30))
    }
}
