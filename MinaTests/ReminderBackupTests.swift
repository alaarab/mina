import CoreData
import UserNotifications
import XCTest
@testable import Mina

/// Phones without AlarmKit have only the "getting hungry" reminder. Ala has the
/// night until 2:00 and Kiley from then on, and iCloud may not tell Kiley's
/// phone of the feed in time.
final class ReminderBackupTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        Prefs.defaults.set(true, forKey: Reminders.feedKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: at(0, 0).addingTimeInterval(-20 * 86_400), in: context)
        try schedule(mine: (21 * 60, 2 * 60), kileys: (2 * 60, 7 * 60))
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

    private func schedule(mine: (Int, Int), kileys: (Int, Int)) throws {
        baby.shiftsJSON = String(data: try JSONEncoder().encode([
            ShiftBlock(name: "Ala", deviceID: Prefs.deviceID, startMinute: mine.0, endMinute: mine.1),
            ShiftBlock(name: "Kiley", deviceID: "kileys-phone", startMinute: kileys.0, endMinute: kileys.1),
        ]), encoding: .utf8)
        try context.save()
    }

    private func bottle(_ date: Date) throws { try logbook.add(EntryDraft(kind: .bottle, startedAt: date), to: baby, in: context) }

    private func reminder(_ now: Date, alarmRings: Bool = false) throws -> (content: UNNotificationContent, at: Date)? {
        let outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: now))
        guard let request = Reminders.feedRequest(for: outlook, alarmRings: alarmRings, now: now) else { return nil }
        return (request.content, now.addingTimeInterval(try XCTUnwrap(request.trigger as? UNTimeIntervalNotificationTrigger).timeInterval))
    }

    func testThePhoneGoingOffDutyBacksUpHalfAnHourLater() throws {
        let backup = try XCTUnwrap(reminder(at(0, 31)))
        XCTAssertEqual(backup.at.timeIntervalSince(at(4, 0)), 0, accuracy: 1)
        XCTAssertEqual(backup.content.title, "No feed logged for Mina yet")
        XCTAssertTrue(backup.content.body.contains("Kiley's shift"), backup.content.body)
        XCTAssertTrue(backup.content.body.contains(Format.time(at(3, 30))), backup.content.body)
        XCTAssertEqual(try XCTUnwrap(reminder(at(3, 40))).at.timeIntervalSince(at(4, 0)), 0, accuracy: 1, "opening Mina after it was due keeps it")
    }

    func testABottleLoggedAfterTheHandoverStillCounts() throws {
        try bottle(at(1, 50))
        XCTAssertNotNil(try reminder(at(2, 10)))
    }

    func testKileysFeedMovesItOutOfTheWay() throws {
        try bottle(at(3, 20))
        logbook.lastFeed(for: baby, in: context)?.deviceID = "kileys-phone"
        // Fed in Kiley's shift, and due again in it.
        XCTAssertNil(try reminder(at(3, 21)))
    }

    func testKileysPhoneIsRemindedOnTime() throws {
        try schedule(mine: (2 * 60, 7 * 60), kileys: (21 * 60, 2 * 60))
        let onTime = try XCTUnwrap(reminder(at(0, 31)))
        XCTAssertEqual(onTime.at.timeIntervalSince(at(3, 30)), 0, accuracy: 1)
        XCTAssertEqual(onTime.content.title, "Mina is probably getting hungry")
    }

    func testNoBackupWhereOneIsNotWanted() throws {
        XCTAssertNil(try reminder(at(0, 31), alarmRings: true), "the alarm backs up by itself")
        Quiet.hoursOn = true
        Quiet.hoursStart = 3 * 60 + 45
        Quiet.hoursEnd = 7 * 60
        XCTAssertNil(try reminder(at(0, 31)), "quiet at 4:00")
        Quiet.hoursOn = false
        baby.onDutyDeviceID = "kileys-phone"
        XCTAssertNil(try reminder(at(0, 31)), "Kiley tapped \"I'm on\", phone in hand")
        baby.onDutyDeviceID = nil
        Prefs.defaults.set(false, forKey: Reminders.feedKey)
        XCTAssertNil(try reminder(at(0, 31)))
    }
}
