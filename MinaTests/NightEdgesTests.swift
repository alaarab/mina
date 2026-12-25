import CoreData
import XCTest
@testable import Mina

/// Edges of a night that could move without another test failing: an alarm iOS can't
/// tell about, a feed from this parent's iPad, a handover at half past, and the two
/// nights in which the clocks change.
@MainActor
final class NightEdgesTests: XCTestCase {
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
        Prefs.defaults.set("Sam", forKey: Prefs.nameKey)
    }

    override func tearDown() async throws {
        clear()
        alarms = [:]
        (baby, logbook) = (nil, nil)
    }

    private func clear() {
        for key in Prefs.defaults.dictionaryRepresentation().keys where key.hasPrefix("feedAlarm") || key.hasPrefix("quiet.") { Prefs.defaults.removeObject(forKey: key) }
        for key in [Prefs.nameKey, Prefs.selectedBabyKey] { Prefs.defaults.removeObject(forKey: key) }
    }

    private func at(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    /// Sam, whose phone this is, is on from 9 PM until `handover`, and Kim from then to 7.
    private func handOver(at handover: Int) throws {
        baby.shiftsJSON = String(data: try JSONEncoder().encode([
            ShiftBlock(name: "Sam", deviceID: Prefs.deviceID, startMinute: 21 * 60, endMinute: handover),
            ShiftBlock(name: "Kim", deviceID: "kims-phone", startMinute: handover, endMinute: 7 * 60),
        ]), encoding: .utf8)
        try context.save()
    }

    /// The alarms after a look at `now`. iOS doesn't always say which it holds.
    private func look(at now: Date, isTold: Bool = true) async throws -> [Date] {
        let system = AlarmSystem(held: { isTold ? Array(self.alarms.keys) : nil }, cancel: { self.alarms[$0] = nil }, schedule: { id, date, _ in
            self.alarms[id] = date
            return true
        })
        let babies = try XCTUnwrap(FeedAlerts.outlooks(logbook: logbook, in: context, now: now))
        await FeedAlarmSlot.sync(babies, forgetting: [], with: system, settingsChanged: false, now: now)
        FeedAlarmSlot.remember(babies, logOpened: true)
        return alarms.values.sorted()
    }

    /// Taken for no alarm at all, the one that was ringing or snoozed was cancelled.
    func testAnAlarmThatRingsStaysWhenIOSCannotSayWhatItHas() async throws {
        try logbook.add(EntryDraft(kind: .bottle, startedAt: at(0, 30)), to: baby, in: context)
        let set = try await look(at: at(0, 31))
        XCTAssertEqual(set, [at(3, 30)])
        let ringing = try await look(at: at(3, 31), isTold: false)
        XCTAssertEqual(ringing, [at(3, 30)])
    }

    /// The 1:50 bottle, written down on Sam's iPad. She is due in Kim's shift, whose
    /// phone may not have heard: Sam's rings half an hour later, as if it was logged there.
    func testAFeedLoggedOnTheParentsIPadIsBackedUp() async throws {
        try handOver(at: 2 * 60)
        let feed = try logbook.add(EntryDraft(kind: .bottle, startedAt: at(1, 50)), to: baby, in: context)
        (feed.deviceID, feed.loggedBy) = ("sams-ipad", "Sam")
        try context.save()
        let set = try await look(at: at(2, 5))
        XCTAssertEqual(set, [at(5, 20)])
    }

    func testAHandoverAtHalfPast() async throws {
        try handOver(at: 2 * 60 + 30)
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: baby, at: at(2, 29)))
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: baby, at: at(2, 30)))
        XCTAssertEqual(Shifts.onDutyName(for: baby, at: at(2, 45)), "Kim")
    }

    /// Alerts turned back on for one night: the 6:30 feed after the clocks went back
    /// fell into an hour that was quiet again.
    func testQuietHoursEndOnTimeInTheNightsTheClocksChange() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)))
        }
        Quiet.hoursOn = true
        Quiet.hoursStart = 22 * 60
        Quiet.hoursEnd = 7 * 60
        for (evening, morning) in [(try date(3, 7, 23), try date(3, 8, 7)), (try date(10, 31, 23), try date(11, 1, 7))] {
            Quiet.hoursSkippedUntil = nil
            XCTAssertEqual(Quiet.end(now: evening, calendar: calendar), morning)
            Quiet.resume(now: evening, calendar: calendar)
            XCTAssertFalse(Quiet.isQuiet(at: morning.addingTimeInterval(-30 * 60), calendar: calendar))
        }
    }
}
