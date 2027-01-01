import CoreData
import UserNotifications
import XCTest
@testable import Mina

/// Phones without AlarmKit have only the "getting hungry" reminder. Sam has the
/// night until 2:00 and Kim from then on, and iCloud may not tell Kim's
/// phone of the feed in time.
final class ReminderBackupTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        Prefs.defaults.set(true, forKey: Reminders.feedKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: at(0, 0).addingTimeInterval(-20 * 86_400), in: context)
        try schedule(mine: (21 * 60, 2 * 60), kims: (2 * 60, 7 * 60))
        // A steady three hours, the last at 12:30.
        for hours in [9.0, 6, 3, 0] { try bottle(at(0, 30).addingTimeInterval(-hours * 3600)) }
    }

    override func tearDown() {
        for key in [Reminders.feedKey, Quiet.hoursStartKey, Quiet.hoursEndKey] { Prefs.defaults.removeObject(forKey: key) }
        Quiet.hoursOn = false
        Quiet.until = nil
        baby = nil
        logbook = nil
    }

    private func at(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    private func schedule(mine: (Int, Int), kims: (Int, Int)) throws {
        baby.shiftsJSON = String(data: try JSONEncoder().encode([
            ShiftBlock(name: "Sam", deviceID: Prefs.deviceID, startMinute: mine.0, endMinute: mine.1),
            ShiftBlock(name: "Kim", deviceID: "kims-phone", startMinute: kims.0, endMinute: kims.1),
        ]), encoding: .utf8)
        try context.save()
    }

    private func bottle(_ date: Date) throws { try logbook.add(EntryDraft(kind: .bottle, startedAt: date), to: baby, in: context) }

    private func reminder(_ now: Date, alarmRings: Bool = false) throws -> (content: UNNotificationContent, at: Date)? {
        let outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: now))
        guard let request = Reminders.feedRequest(for: outlook, alarmRings: alarmRings, now: now) else { return nil }
        return (request.content, now.addingTimeInterval(try XCTUnwrap(request.trigger as? UNTimeIntervalNotificationTrigger).timeInterval))
    }

    @MainActor
    func testFailedRegistrationDoesNotCountAsDelivery() async throws {
        try schedule(mine: (2 * 60, 7 * 60), kims: (21 * 60, 2 * 60))
        let now = at(3, 10)
        var outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: now))
        outlook.reminderNeed.isAttended = false
        let request = try XCTUnwrap(Reminders.feedRequest(for: outlook, alarmRings: false, now: now))
        do {
            try await Reminders.register(request) { _ in throw CocoaError(.fileWriteUnknown) }
            XCTFail("Registration should fail")
        } catch {}
        XCTAssertNotNil(Reminders.feedRequest(for: outlook, alarmRings: false, now: at(3, 31)))
    }

    func testThePhoneGoingOffDutyBacksUpHalfAnHourLater() throws {
        let backup = try XCTUnwrap(reminder(at(0, 31)))
        XCTAssertEqual(backup.at.timeIntervalSince(at(4, 0)), 0, accuracy: 1)
        XCTAssertEqual(backup.content.title, "No feed logged for Mina yet")
        XCTAssertTrue(backup.content.body.contains("Kim's shift"), backup.content.body)
        XCTAssertTrue(backup.content.body.contains(Format.time(at(3, 30))), backup.content.body)
        XCTAssertEqual(try XCTUnwrap(reminder(at(3, 40))).at.timeIntervalSince(at(4, 0)), 0, accuracy: 1, "opening Mina after it was due keeps it")
    }

    func testABottleLoggedAfterTheHandoverStillCounts() throws {
        try bottle(at(1, 50))
        XCTAssertNotNil(try reminder(at(2, 10)))
    }

    func testKimsFeedMovesItOutOfTheWay() throws {
        try bottle(at(3, 20))
        logbook.lastFeed(for: baby, in: context)?.deviceID = "kims-phone"
        // Fed in Kim's shift, and due again in it.
        XCTAssertNil(try reminder(at(3, 21)))
    }

    func testKimsPhoneIsRemindedOnTime() throws {
        try schedule(mine: (2 * 60, 7 * 60), kims: (21 * 60, 2 * 60))
        let onTime = try XCTUnwrap(reminder(at(0, 31)))
        XCTAssertEqual(onTime.at.timeIntervalSince(at(3, 30)), 0, accuracy: 1)
        XCTAssertEqual(onTime.content.title, "Mina is probably getting hungry")
    }

    @MainActor
    func testOnlyAnAlarmSetForThisFeedReplacesItsReminder() async throws {
        let now = at(0, 31)
        let keys = [FeedAlarm.onKey, FeedAlarm.gapKey]
        let before = Prefs.defaults.dictionaryRepresentation()
        defer { for key in keys { Prefs.defaults.set(before[key], forKey: key) } }
        (FeedAlarm.isOn, FeedAlarm.gapMinutes) = (true, 120)
        let outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: now))
        var system = AlarmSystem(held: { [] }, cancel: { _ in }, schedule: { _, _, _ in false })
        await FeedAlarmSlot.sync([outlook], forgetting: [], with: system, settingsChanged: false, now: now)
        XCTAssertEqual(Reminders.requests(for: [outlook], now: now).set.first?.content.title, "No feed logged for Mina yet")
        system.schedule = { _, _, _ in true }
        Quiet.until = at(3, 15)
        await FeedAlarmSlot.sync([outlook], forgetting: [], with: system, settingsChanged: false, now: now)
        XCTAssertEqual(Reminders.requests(for: [outlook], now: now).set.count, 1, "quiet at 3 but not at 4")
        Quiet.until = nil
        await FeedAlarmSlot.sync([outlook], forgetting: [], with: system, settingsChanged: false, now: now)
        XCTAssertTrue(Reminders.requests(for: [outlook], now: now).set.isEmpty)
        var onDuty = outlook
        onDuty.reminderNeed.onDutyThen = true
        XCTAssertNotNil(Reminders.feedRequest(for: onDuty, now: now), "in her own shift a parent has both, if both are on")
        var twin = outlook
        twin.babyID = UUID().uuidString
        XCTAssertNotNil(Reminders.feedRequest(for: twin, now: now))
    }

    @MainActor
    func testCorrectingTheBottleAfterStoppingItsAlarmDoesNotSendABackup() async throws {
        let before = (FeedAlarm.isOn, FeedAlarm.gapMinutes)
        defer { (FeedAlarm.isOn, FeedAlarm.gapMinutes) = before }
        (FeedAlarm.isOn, FeedAlarm.gapMinutes) = (true, 120)
        var alarms: [UUID: Date] = [:]
        let system = AlarmSystem(held: { Array(alarms.keys) }, cancel: { alarms[$0] = nil }, schedule: { id, date, _ in
            alarms[id] = date
            return true
        })
        let first = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: at(0, 31)))
        await FeedAlarmSlot.sync([first], forgetting: [], with: system, settingsChanged: false, now: at(0, 31))
        XCTAssertEqual(Array(alarms.values), [at(3, 0)])
        XCTAssertNil(Reminders.feedRequest(for: first, now: at(0, 31)))
        FeedAlarmSlot(babyID: first.babyID).stop(with: system, now: at(3, 0))
        logbook.lastFeed(for: baby, in: context)?.startedAt = at(0, 0)
        let now = at(3, 5)
        let corrected = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: now))
        XCTAssertEqual(corrected.reminder?.expectedAt, at(3, 0))
        await FeedAlarmSlot.sync([corrected], forgetting: [], with: system, settingsChanged: false, now: now)
        XCTAssertTrue(alarms.isEmpty)
        XCTAssertNil(Reminders.feedRequest(for: corrected, now: now))
    }

    func testNoBackupWhereOneIsNotWanted() throws {
        XCTAssertNil(try reminder(at(0, 31), alarmRings: true), "the alarm backs up by itself")
        Quiet.hoursOn = true
        Quiet.hoursStart = 3 * 60 + 45
        Quiet.hoursEnd = 7 * 60
        XCTAssertNil(try reminder(at(0, 31)), "quiet at 4:00")
        Quiet.hoursOn = false
        baby.onDutyDeviceID = "kims-phone"
        XCTAssertNil(try reminder(at(0, 31)), "Kim tapped \"I'm on\", phone in hand")
        baby.onDutyDeviceID = nil
        Prefs.defaults.set(false, forKey: Reminders.feedKey)
        XCTAssertNil(try reminder(at(0, 31)))
    }
}
