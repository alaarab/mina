import CoreData
import XCTest
@testable import Mina

/// One night on two phones, by what Today says on each. The last feed, who is on
/// and this phone's alarm are three rows from three places: no two of them may
/// say different things, or the same thing twice.
@MainActor
final class OneNightOnTodayTests: XCTestCase {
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
        dads = nil
        moms = nil
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        let evening = calendar.date(from: DateComponents(year: 2026, month: 5, day: 28, hour: 21))!
        let time = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: evening)!
        return hour < 12 ? calendar.date(byAdding: .day, value: 1, to: time)! : time
    }

    /// Fed at 8 PM. With a plan, Dad has the shift until 2 AM and Mom until 7.
    private func start(planned: Bool, kinds: [SimulatedPhone.Kind] = [.alarm, .alarm]) async throws {
        try SimulatedPhone.startTheNight(dads, moms, kinds: kinds, scheduled: false, evening: at(20))
        let shifts = try JSONEncoder().encode([ShiftBlock(name: "Dad", deviceID: dads.deviceID, startMinute: 21 * 60, endMinute: 2 * 60),
                                               ShiftBlock(name: "Mom", deviceID: moms.deviceID, startMinute: 2 * 60, endMinute: 7 * 60)])
        for phone in [dads!, moms!] {
            phone.baby.shiftsJSON = planned ? String(data: shifts, encoding: .utf8) : nil
            try await phone.refresh(at(20, 5))
        }
    }

    private func sync(_ now: Date) async throws {
        try await moms.hears(from: dads, at: now)
        try await dads.hears(from: moms, at: now)
    }

    /// The rows about tonight, in Today's order and words.
    private func today(_ phone: SimulatedPhone, _ now: Date) async throws -> [String] {
        phone.pass(now)
        return try await phone.use {
            let baby = phone.baby, outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: phone.logbook, in: phone.context, for: baby, now: now))
            let next = NextAlarm.find(for: outlook, held: Array(phone.alarms.keys), snoozed: Array(phone.snoozed.keys), pending: phone.reminder == nil ? [] : ["next-feed.\(outlook.babyID)"], isSupported: true, now: now)
            let turn = Shifts.nextTurn(for: baby, from: now)
            let notice = ShiftAlarmGap.onToday(turn: turn, now: now, isSupported: true, isOn: FeedAlarm.isOn, isBlocked: false, remindersOn: Reminders.feedRemindersOn, isRefused: false,
                                               isQuiet: { Quiet.isQuiet(at: $0) }, dismissed: false, blockedDismissed: false)
            var rows: [String] = []
            let asks = FeedAlarmSlot(babyID: outlook.babyID).unansweredDismissal(lastFeed: outlook.alarm.feed) != nil
            if let next, !next.isSaid(byNotice: notice != nil, quietUntil: Quiet.end(now: now), asksIfSheAte: asks) { rows.append(next.text) }
            if let quiet = Quiet.label(now: now) { rows.append(quiet) }
            if asks { rows.append("Did she eat?") }
            if let who = Shifts.onDutyLabel(for: baby, at: now) {
                rows.append("\(Shifts.thisPhoneIsOn(for: baby, at: now) ? "You're" : "\(who) is") on, \(Shifts.howLong(for: baby, now: now))")
            } else {
                rows.append("Nobody's on. " + ShiftAlarmGap.nobodyOn(isSupported: true, isOn: FeedAlarm.isOn, isBlocked: false, remindersOn: Reminders.feedRemindersOn, isRefused: false, isQuiet: Quiet.isQuiet(at: now), until: Shifts.nextStart(for: baby, after: now)))
            }
            if let notice { rows.append(notice.title(now: now)) }
            return rows
        }
    }

    private func check(_ now: Date, dad: [String], mom: [String], _ step: String, line: UInt = #line) async throws {
        let onDads = try await today(dads, now), onMoms = try await today(moms, now)
        XCTAssertEqual(onDads, dad, "Dad's phone: \(step)", line: line)
        XCTAssertEqual(onMoms, mom, "Mom's phone: \(step)", line: line)
    }

    private func time(_ hour: Int, _ minute: Int = 0) -> String { Format.time(at(hour, minute)) }

    func testHandedOverByHand() async throws {
        try await start(planned: false)
        let everyones = "Nobody's on. Alarms and alerts go to both phones"
        try await check(at(20, 55), dad: ["Alarm at \(time(23))", everyones], mom: ["Alarm at \(time(23))", everyones], "before")

        try await dads.takeOver(at(21))
        try await sync(at(21, 1))
        let dadsOn = "You're on, since \(time(21))", dadIsOn = "Dad is on, since \(time(21))"
        try await check(at(21, 1), dad: ["Alarm at \(time(23))", dadsOn], mom: ["No alarm on this phone: Dad is on at \(time(23))", dadIsOn], "Dad is on")
        try await check(at(23), dad: ["Alarm went off at \(time(23))", dadsOn], mom: ["No alarm on this phone", dadIsOn], "Dad's rings")

        dads.snooze(at(23, 1))
        try await dads.refresh(at(23, 2), onScreen: true)
        try await check(at(23, 2), dad: ["Alarm snoozed, rings again within 10 min", dadsOn], mom: ["No alarm on this phone", dadIsOn], "snoozed")
        try await dads.stop(at(23, 12))
        try await dads.refresh(at(23, 13), onScreen: true)
        try await check(at(23, 13), dad: ["Did she eat?", dadsOn], mom: ["No alarm on this phone", dadIsOn], "stopped, not logged")

        try await dads.bottle(at(23, 15), at: at(23, 25))
        try await moms.bottle(at(1, 40), at: at(1, 50))
        try await sync(at(1, 51))
        try await check(at(1, 51), dad: ["Alarm at \(time(4, 40))", dadsOn], mom: ["Backup alarm at \(time(5, 10)), for Dad's shift", dadIsOn], "Mom fed her")

        try await dads.handOff(at(4))
        try await sync(at(4, 1))
        try await check(at(4, 1), dad: ["Alarm at \(time(4, 40))", everyones], mom: ["Alarm at \(time(4, 40))", everyones], "handed off")
        dads.pass(at(4, 40))
        try await moms.bottle(at(4, 41), at: at(4, 42))
        try await dads.hears(from: moms, at: at(4, 43))
        try await check(at(4, 43), dad: ["Alarm at \(time(7, 41))", everyones], mom: ["Alarm at \(time(7, 41))", everyones], "Mom logged while Dad's rang")
        XCTAssertFalse(dads.isRinging)
    }

    /// "Alarms and alerts go to both phones", next to a backup for the shift that
    /// starts at 9.
    func testByThePlan() async throws {
        try await start(planned: true)
        let everyones = "Nobody's on. Alarms and alerts go to both phones until \(time(21))"
        try await check(at(20, 55), dad: ["Alarm at \(time(23))", everyones], mom: ["Backup alarm at \(time(23, 30)), for Dad's shift", everyones], "before")
        try await dads.bottle(at(23), at: at(23))
        try await sync(at(23, 1))
        try await check(at(23, 1), dad: ["Backup alarm at \(time(2, 30)), for Mom's shift", "You're on, until \(time(2))"],
                        mom: ["Alarm at \(time(2))", "Dad is on, until \(time(2))"], "Dad fed her")
        try await moms.stop(at(2, 1))
        try await moms.refresh(at(2, 1), onScreen: true)
        try await check(at(2, 5), dad: ["Backup alarm at \(time(2, 30)), for Mom's shift", "Mom is on, until \(time(7))"],
                        mom: ["Did she eat?", "You're on, until \(time(7))"], "Mom stopped hers")
    }

    /// "No alarm on this phone" stood above "Alarms and alerts go to both phones".
    func testAPhoneThatWouldNotRingSaysSoOnce() async throws {
        try await start(planned: false)
        try await dads.pause(until: at(7), at: at(21, 30))
        let others = "Nobody's on. Only the other phone can ring, if its alarm is on and it isn't quiet too"
        try await check(at(21, 30), dad: ["Quiet until \(time(7))", others], mom: ["Alarm at \(time(23))", "Nobody's on. Alarms and alerts go to both phones"], "quiet")
        try await dads.pause(until: at(22), at: at(21, 40))
        Prefs.defaults.set(true, forKey: Quiet.hoursOnKey)
        Prefs.defaults.set(23 * 60, forKey: Quiet.hoursStartKey)
        defer { for key in [Quiet.hoursOnKey, Quiet.hoursStartKey] { Prefs.defaults.removeObject(forKey: key) } }
        try await dads.refresh(at(21, 41), onScreen: true)
        let later = try await today(dads, at(21, 41))
        XCTAssertEqual(later, ["No alarm: this phone is quiet at \(time(23))", "Quiet until \(time(22))", others], "quiet again by then, which nothing else says")
    }

    func testDuringAShiftWithTheAlarmOff() async throws {
        try await start(planned: false, kinds: [.reminder, .alarm])
        try await dads.takeOver(at(21))
        let rows = try await today(dads, at(21, 1))
        XCTAssertEqual(rows, ["Reminder at \(time(23)), not an alarm", "You're on, since \(time(21))", "Your feed alarm is off"])
    }

    /// "Did she eat?" stood under "No alarm until the next feed is logged", which is what
    /// it asks about. Whatever still rings for her, or rings on the other phone, stays.
    func testOnlyThatNothingIsSetGivesWayToTheQuestion() async throws {
        let due = at(5)
        XCTAssertTrue(NextAlarm.none(.past, isAlarm: true).isSaid(byNotice: false, quietUntil: nil, asksIfSheAte: true))
        XCTAssertFalse(NextAlarm.none(.past, isAlarm: true).isSaid(byNotice: false, quietUntil: nil, asksIfSheAte: false), "asked, and not answered with a feed")
        for next in [NextAlarm.backup(due, isAlarm: true, partner: "Sam"), .backup(due, isAlarm: false, partner: nil), .alarm(due), .reminder(due), .snoozed, .wentOff(due),
                     .none(.partners("Sam", at: due), isAlarm: true), .none(.partners("Sam", at: nil), isAlarm: true), .none(.missing(due), isAlarm: true), .none(.off, isAlarm: true), .none(.blocked, isAlarm: true)] {
            XCTAssertFalse(next.isSaid(byNotice: false, quietUntil: nil, asksIfSheAte: true), next.text)
        }
    }
}
