import CoreData
import UserNotifications
import XCTest
@testable import Mina

/// What the log, the shifts and quiet ask of this phone's alarm and reminder.
final class FeedAlertsTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current

    override func setUp() {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        FeedAlarm.isOn = true
        FeedAlarm.gapMinutes = 180
    }

    override func tearDown() {
        logbook = nil
        Quiet.until = nil
        Quiet.hoursOn = false
        Prefs.selectedBabyID = nil
        for key in [FeedAlarm.onKey, FeedAlarm.gapKey] { Prefs.defaults.removeObject(forKey: key) }
    }

    private func at(_ hour: Int, _ minute: Int) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    private func bottle(at date: Date, for baby: Baby) throws {
        var draft = EntryDraft(kind: .bottle, startedAt: date)
        draft.amountML = 90
        try logbook.add(draft, to: baby, in: context)
    }

    func testFeedsMoreThanAnHourAheadCannotFillTheFetchLimit() throws {
        let now = at(12, 0)
        let baby = try logbook.createBaby(name: "Mina", birthDate: now.addingTimeInterval(-30 * 86_400), in: context)
        for hour in [3, 6, 9, 12] { try bottle(at: at(hour, 0), for: baby) }
        for minute in 1...12 { try bottle(at: at(13, minute), for: baby) }
        let outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: now))
        XCTAssertEqual(outlook.alarm.due, at(15, 0))
        XCTAssertEqual(TodayLog.nextFeed(for: baby, now: now, logbook: logbook, in: context)?.expectedAt, at(15, 0))
        XCTAssertEqual(SpokenStatus(of: baby, in: context, logbook: logbook, now: now).milk?.startedAt, now)
        try logbook.add(EntryDraft(kind: .nursing, startedAt: at(13, 0)), to: baby, in: context)
        XCTAssertEqual(logbook.lastFeed(for: baby, now: now, in: context)?.startedAt, at(13, 0))
    }

    @MainActor
    func testSettingTheClockBackKeepsBothAlertsForTheOnlyBottle() async throws {
        let baby = try logbook.createBaby(name: "Mina", birthDate: at(0, 0), in: context)
        let before = Reminders.feedRemindersOn
        defer { Reminders.feedRemindersOn = before }
        Reminders.feedRemindersOn = true
        try bottle(at: at(12, 0), for: baby)
        var alarms: [UUID: Date] = [:]
        let system = AlarmSystem(held: { Array(alarms.keys) }, cancel: { alarms[$0] = nil }, schedule: { id, date, _ in
            alarms[id] = date
            return true
        })
        @MainActor func refresh(_ now: Date) async throws -> Date {
            let outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: now))
            await FeedAlarmSlot.sync([outlook], forgetting: [], with: system, settingsChanged: false, now: now)
            let pending = Set(Reminders.requests(for: [outlook], now: now).set.map(\.identifier))
            return try XCTUnwrap(Reminders.scheduled(for: outlook.babyID, among: pending, now: now)?.date)
        }
        let reminder = try await refresh(at(12, 0)), armed = alarms
        XCTAssertEqual(Array(armed.values), [at(15, 0)])
        let after = try await refresh(at(10, 5))
        XCTAssertEqual(alarms, armed)
        XCTAssertEqual(after, reminder)
    }

    func testTheShiftAtRingTimeDecidesNotTheShiftAtTheFeed() throws {
        let baby = try logbook.createBaby(name: "Test", birthDate: at(0, 0), in: context)
        let mine = ShiftBlock(name: "Me", deviceID: Prefs.deviceID, startMinute: 21 * 60, endMinute: 2 * 60)
        let theirs = ShiftBlock(name: "Partner", deviceID: "other-phone", startMinute: 2 * 60, endMinute: 7 * 60)
        try Shifts.save([mine, theirs], to: baby, in: context)

        try bottle(at: at(0, 30), for: baby)
        var outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: at(0, 31)))
        XCTAssertEqual(outlook.alarm.due, at(3, 30))
        XCTAssertFalse(outlook.alarm.onDutyThen, "3:30 is the partner's, though it's my block when she's fed")

        try bottle(at: at(4, 30), for: baby)
        outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: at(4, 31)))
        XCTAssertTrue(outlook.alarm.onDutyThen, "7:30 is outside every block, though it's the partner's now")
    }

    /// Ring after: Predicted. She was fed at noon, for 3 PM; then the partner's
    /// offline feeds arrive and shorten her rhythm to an hour.
    func testASpentPredictionDoesNotCancelTheAlarm() throws {
        let baby = try logbook.createBaby(name: "Test", birthDate: Date(timeIntervalSince1970: 1_779_000_000), in: context)
        FeedAlarm.gapMinutes = 0
        for hour in [0, 3, 6, 9, 12] { try bottle(at: at(hour, 0), for: baby) }
        let first = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: at(12, 1))).alarm
        XCTAssertEqual(FeedAlarmPlan.step(for: first, armed: .init(), now: at(12, 1)), .arm(at(15, 0)))

        for (hour, minute) in [(7, 0), (8, 0), (10, 0), (11, 0)] { try bottle(at: at(hour, minute), for: baby) }
        let now = at(14, 5)
        let outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: now))
        XCTAssertNil(outlook.reminder, "Today no longer makes this guess either")
        var armed = FeedAlarmPlan.Armed(feed: at(12, 0), ringsAt: at(15, 0), isScheduled: true)
        XCTAssertEqual(FeedAlarmPlan.step(for: outlook.alarm, armed: armed, now: now), .keep)
        armed.isScheduled = false
        XCTAssertEqual(FeedAlarmPlan.step(for: outlook.alarm, armed: armed, now: now), .clear, "nothing new is set by it")

        FeedAlarm.isOn = false
        let off = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: now)).alarm
        armed.isScheduled = true
        XCTAssertEqual(FeedAlarmPlan.step(for: off, armed: armed, now: now), .clear)
    }

    func testAPauseThatEndsFirstLeavesTheAlarm() throws {
        let baby = try logbook.createBaby(name: "Test", birthDate: at(0, 0), in: context)
        try bottle(at: at(12, 0), for: baby)
        Quiet.until = Quiet.Pause.hour.until(from: at(13, 0))
        var outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: at(13, 0)))
        XCTAssertEqual(FeedAlarmPlan.step(for: outlook.alarm, armed: .init(), now: at(13, 0)), .arm(at(15, 0)), "quiet ends at 2, the alarm is for 3")
        Quiet.until = Quiet.Pause.threeHours.until(from: at(13, 0))
        outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: at(13, 0)))
        XCTAssertEqual(FeedAlarmPlan.step(for: outlook.alarm, armed: .init(), now: at(13, 0)), .clear)
    }

    func testTheOtherTwinsBottleDoesNotMoveTheAlarm() throws {
        let mina = try logbook.createBaby(name: "Mina", birthDate: at(0, 0), in: context)
        let olivia = try logbook.createBaby(name: "Olivia", birthDate: at(0, 0), in: context)
        Prefs.selectedBabyID = mina.id
        try bottle(at: at(12, 30), for: mina)
        try bottle(at: at(15, 0), for: olivia)
        let outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: at(15, 1)))
        XCTAssertEqual(outlook.babyName, "Mina")
        XCTAssertEqual(outlook.alarm.due, at(15, 30))
    }

    func testNothingToRingForWithTheAlarmOffOrNoFeeds() throws {
        XCTAssertNil(FeedAlerts.outlook(logbook: logbook, in: context, now: at(12, 0))?.alarm.due)
        let baby = try logbook.createBaby(name: "Test", birthDate: at(0, 0), in: context)
        XCTAssertNil(FeedAlerts.outlook(logbook: logbook, in: context, now: at(12, 0))?.alarm.due)
        try bottle(at: at(12, 0), for: baby)
        FeedAlarm.isOn = false
        let outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: at(12, 1)))
        XCTAssertNil(outlook.alarm.due)
        XCTAssertNotNil(outlook.reminder, "the reminder follows its own switch")
    }
}
