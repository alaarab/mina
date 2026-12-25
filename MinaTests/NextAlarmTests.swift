import CoreData
import XCTest
@testable import Mina

/// Today says when this phone will ring. A parent goes back to sleep on that,
/// so it has to be what iOS holds, not what the log would like.
@MainActor
final class NextAlarmTests: XCTestCase {
    private var dads: SimulatedPhone!
    private var moms: SimulatedPhone!
    private var before: [String: Any] = [:]
    private let calendar = Calendar.current

    override func setUp() async throws {
        before = SimulatedPhone.settings()
        dads = try SimulatedPhone("Dad")
        moms = try SimulatedPhone("Mom")
    }

    override func tearDown() async throws {
        SimulatedPhone.restore(before)
        for key in [Quiet.hoursOnKey, FeedAlarm.blockedKey, Reminders.refusedKey] { Prefs.defaults.removeObject(forKey: key) }
        dads = nil
        moms = nil
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        let evening = calendar.date(from: DateComponents(year: 2026, month: 5, day: 28, hour: 21))!
        let time = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: evening)!
        return hour < 12 ? calendar.date(byAdding: .day, value: 1, to: time)! : time
    }

    private func start(_ kinds: [SimulatedPhone.Kind] = [.alarm, .alarm], scheduled: Bool = false, evening: Date) throws {
        try SimulatedPhone.startTheNight(dads, moms, kinds: kinds, scheduled: scheduled, evening: evening)
        guard scheduled else { return }
        let shifts = try JSONEncoder().encode([ShiftBlock(name: "Dad", deviceID: dads.deviceID, startMinute: 21 * 60, endMinute: 2 * 60),
                                               ShiftBlock(name: "Mom", deviceID: moms.deviceID, startMinute: 2 * 60, endMinute: 7 * 60)])
        for phone in [dads!, moms!] { phone.baby.shiftsJSON = String(data: shifts, encoding: .utf8) }
    }

    /// What Today says on this phone, with what iOS holds unless told otherwise.
    private func says(_ phone: SimulatedPhone, at now: Date, held: [UUID]?? = nil) async throws -> NextAlarm? {
        try await phone.use {
            let baby = try XCTUnwrap(FeedAlerts.outlook(logbook: phone.logbook, in: phone.context, for: phone.baby, now: now))
            return NextAlarm.find(for: baby, held: held ?? Array(phone.alarms.keys), snoozed: Array(phone.snoozed.keys), pending: phone.reminder == nil ? [] : ["next-feed.\(baby.babyID)"], isSupported: true, now: now)
        }
    }

    func testItIsTheAlarmThatIsSetAndNoneThatIsNot() async throws {
        try start(evening: at(21))
        let fed = at(0, 12)
        try await dads.bottle(fed, at: fed)
        let set = try await says(dads, at: at(1))
        XCTAssertEqual(set, .alarm(at(3, 12)))
        XCTAssertEqual(set?.text, "Alarm at \(Format.time(at(3, 12)))")
        let lost = try await says(dads, at: at(1), held: .some([]))
        XCTAssertEqual(lost, NextAlarm.none(.missing(at(3, 12)), isAlarm: true), "iOS has no such alarm")
        XCTAssertEqual(lost?.fix, .tryAgain)
        XCTAssertEqual(lost?.textAfterTrying, "iOS didn't set it this time either. Set an alarm in the Clock app for \(Format.time(at(3, 12)))")
        XCTAssertNil(set?.fix)
        let unknown = try await says(dads, at: at(1), held: .some(nil))
        XCTAssertNil(unknown, "iOS can't say, so Today doesn't either")
    }

    func testItGoesOffIsSnoozedThenStopped() async throws {
        try start(evening: at(21))
        try await dads.refresh(at(22))
        dads.pass(at(0))
        let ringing = try await says(dads, at: at(0))
        XCTAssertEqual(ringing, .wentOff(at(0)))
        XCTAssertEqual(ringing?.text, "Alarm went off at \(Format.time(at(0)))", "it said snoozed while it rang")
        dads.snooze(at(0))
        try await dads.refresh(at(0, 2), onScreen: true)
        let snoozed = try await says(dads, at: at(0, 2))
        XCTAssertEqual(snoozed, .snoozed)
        try await dads.stop(at(0, 5))
        try await dads.refresh(at(0, 6), onScreen: true)
        let stopped = try await says(dads, at: at(0, 6))
        XCTAssertEqual(stopped, NextAlarm.none(.past, isAlarm: true))
        XCTAssertEqual(stopped?.text, "No alarm until the next feed is logged")
    }

    /// Stopped at midnight, and then the 9 PM bottle was really at 9:10. The alarm
    /// stays stopped, and "iOS didn't set it" would be about nothing.
    func testAStoppedAlarmWhoseFeedIsCorrectedALittle() async throws {
        try start(evening: at(18))
        let bottle = try await dads.bottle(at(21), at: at(21))
        try await dads.stop(at(0, 1))
        try await dads.correct(bottle, to: at(21, 10), at: at(0, 2))
        let stopped = try await says(dads, at: at(0, 2))
        XCTAssertEqual(stopped, NextAlarm.none(.past, isAlarm: true))
    }

    /// Dad's 12:12 feed is due in Mom's shift. Dad's phone logged it, and backs up.
    func testTheOtherParentIsOn() async throws {
        try start(scheduled: true, evening: at(21))
        try await dads.bottle(at(0, 12), at: at(0, 12))
        let backup = try await says(dads, at: at(1))
        XCTAssertEqual(backup, .backup(at(3, 42), isAlarm: true, partner: "Mom"))
        XCTAssertEqual(backup?.text, "Backup alarm at \(Format.time(at(3, 42))), for Mom's shift")

        // Mom says "I'm on", phone in hand: nothing to back up.
        try await moms.hears(from: dads, at: at(1))
        try await moms.takeOver(at(1, 5))
        try await dads.hears(from: moms, at: at(1, 6))
        let none = try await says(dads, at: at(1, 6))
        XCTAssertEqual(none, NextAlarm.none(.partners("Mom", at: at(3, 12)), isAlarm: true))
        XCTAssertEqual(none?.text, "No alarm on this phone: Mom is on at \(Format.time(at(3, 12)))")
        let theirs = try await says(moms, at: at(1, 6))
        XCTAssertEqual(theirs, .alarm(at(3, 12)))
    }

    /// Mom's phone rang, and Dad's said "No alarm until the next feed is logged".
    func testWhileTheOtherPhoneRings() async throws {
        try start(evening: at(21))
        try await moms.takeOver(at(21, 5))
        try await dads.hears(from: moms, at: at(21, 6))
        try await moms.refresh(at(0, 1), onScreen: true)
        try await dads.refresh(at(0, 1), onScreen: true)
        let rings = try await says(moms, at: at(0, 1))
        XCTAssertEqual(rings, .wentOff(at(0)))
        let silent = try await says(dads, at: at(0, 1))
        XCTAssertEqual(silent?.text, "No alarm on this phone")
    }

    func testPausedOverTheNextFeedAndPastIt() async throws {
        try start(evening: at(21))
        try await dads.pause(until: at(1), at: at(22))
        let quiet = try await says(dads, at: at(22))
        XCTAssertEqual(quiet, NextAlarm.none(.quiet(at(0)), isAlarm: true))
        XCTAssertEqual(quiet?.text, "No alarm: this phone is quiet at \(Format.time(at(0)))")
        try await dads.pause(until: at(23), at: at(22, 5))
        let set = try await says(dads, at: at(22, 5))
        XCTAssertEqual(set, .alarm(at(0)), "due after the pause")
    }

    func testAReminderIsNotCalledAnAlarm() async throws {
        try start([.reminder, .alarm], evening: at(21))
        try await dads.refresh(at(21, 30))
        let set = try await says(dads, at: at(21, 30))
        XCTAssertEqual(set, .reminder(at(0)))
        XCTAssertEqual(set?.text, "Reminder at \(Format.time(at(0))), not an alarm")
        Prefs.defaults.set(true, forKey: Reminders.refusedKey)
        let refused = try await says(dads, at: at(21, 30))
        XCTAssertEqual(refused?.text, "No reminder: notifications are off for Mina")
    }

    func testOffAndBlocked() async throws {
        try start(evening: at(21))
        try await dads.use {
            let baby = try XCTUnwrap(FeedAlerts.outlook(logbook: dads.logbook, in: dads.context, for: dads.baby, now: at(22)))
            Prefs.defaults.set(true, forKey: FeedAlarm.blockedKey)
            let blocked = NextAlarm.find(for: baby, held: [], pending: [], isSupported: true, now: at(22))
            XCTAssertEqual(blocked?.text, "No alarm: alarms are off for Mina")
            XCTAssertEqual(blocked?.fix, .openSettings)
            FeedAlarm.isOn = false
            let off = NextAlarm.find(for: baby, held: [], pending: [], isSupported: true, now: at(22))
            XCTAssertEqual(off?.text, "Feed alarm is off on this phone")
            XCTAssertEqual(off?.fix, .turnOn)
            XCTAssertEqual(NextAlarm.find(for: baby, held: nil, pending: [], isSupported: false, now: at(22))?.text, "Feed reminder is off on this phone", "before iOS 26 there is only that")
        }
    }

    func testNothingIsSaidBeforeTheFirstFeed() throws {
        XCTAssertNil(NextAlarm.find(for: FeedAlerts.Outlook(), held: [], pending: [], isSupported: true))
    }
}
