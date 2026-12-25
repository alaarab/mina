import CoreData
import XCTest
@testable import Mina

/// Since when this phone was quiet, or somebody else on, for the parent who
/// comes on. Mina mostly didn't run in that time.
final class WhileOffTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var noted = WhileOff()
    private let keys = [WhileOff.key, Invite.joinedKey, Prefs.nameKey, Quiet.untilKey, Quiet.pausedAtKey, Quiet.hoursOnKey, Quiet.hoursStartKey, Quiet.hoursEndKey, Quiet.hoursSkippedUntilKey]

    override func setUpWithError() throws {
        for key in keys { Prefs.defaults.removeObject(forKey: key) }
        Prefs.defaults.set("Sam", forKey: Prefs.nameKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: at(-90, 0), in: context)
        noted = WhileOff()
    }

    override func tearDown() {
        for key in keys { Prefs.defaults.removeObject(forKey: key) }
        baby = nil
        logbook = nil
    }

    /// Day 0 is June 10.
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 10 + day, hour: hour, minute: minute))!
    }

    private func look(_ now: Date, isOpen: Bool = false) {
        noted.look(at: baby, now: now)
        guard isOpen else { return }
        Prefs.defaults.set(String(decoding: try! JSONEncoder().encode(noted), as: UTF8.self), forKey: WhileOff.key)
        WhileOff.opened(at: now)
        noted = saved
    }
    private var saved: WhileOff { WhileOff.read(Prefs.defaults.string(forKey: WhileOff.key)) }
    private func since(_ now: Date) -> Date? { noted.due(for: [baby], now: now)?.since }

    private func quietHours(_ start: Int = 22, _ end: Int = 7) { (Quiet.hoursOn, Quiet.hoursStart, Quiet.hoursEnd) = (true, start * 60, end * 60) }
    private func plan(_ blocks: (name: String, from: Int, to: Int)...) throws {
        baby.shiftsJSON = String(data: try JSONEncoder().encode(blocks.map {
            ShiftBlock(name: $0.name, deviceID: $0.name == "Sam" ? Prefs.deviceID : "kims-phone", startMinute: $0.from * 60, endMinute: $0.to * 60)
        }), encoding: .utf8)
    }
    private func on(_ name: String?, since date: Date? = nil) {
        (baby.onDutyDeviceID, baby.onDutyName, baby.onDutySince) = (name.map { $0 == "Sam" ? Prefs.deviceID : "kims-phone" }, name, name == nil ? nil : date)
    }

    // MARK: Hours and shifts, which tell it themselves

    func testQuietHoursNobodyOpenedMinaIn() {
        quietHours()
        look(at(0, 20))
        XCTAssertNil(since(at(0, 21, 59)))
        XCTAssertNil(since(at(1, 3)), "while it's quiet, Today says that")
        XCTAssertNil(since(at(1, 6, 59)))
        XCTAssertEqual(since(at(1, 7)), at(0, 22))
        XCTAssertEqual(since(at(1, 7, 40)), at(0, 22))
    }

    func testAShiftOfKims() throws {
        try plan(("Kim", 22, 6))
        look(at(0, 20))
        XCTAssertNil(since(at(1, 5)))
        XCTAssertEqual(since(at(1, 6, 5)), at(0, 22))
    }

    func testAShiftOfHisOwnAfterKims() throws {
        try plan(("Kim", 14, 2), ("Sam", 2, 14))
        look(at(0, 13))
        XCTAssertEqual(since(at(1, 2)), at(0, 14))
    }

    /// Nobody was on before his own: this phone rang and was told of everything.
    func testWithNobodyOnBeforeHisShiftHeMissedNothing() throws {
        try plan(("Sam", 22, 6))
        look(at(0, 20))
        XCTAssertNil(since(at(0, 22, 5)))
        on("Sam", since: at(0, 21))
        XCTAssertNil(since(at(0, 21, 1)))
    }

    func testQuietAndThenKimsIsOne() throws {
        quietHours(22, 6)
        try plan(("Kim", 5, 9))
        look(at(0, 20))
        XCTAssertNil(since(at(1, 7)))
        XCTAssertEqual(since(at(1, 9, 30)), at(0, 22))
    }

    /// Switched on over breakfast. Last night this phone rang.
    func testHoursThatWereNotThereLastNight() throws {
        look(at(0, 20))
        quietHours()
        look(at(1, 8))
        XCTAssertNil(since(at(1, 8)))
        try plan(("Kim", 20, 6))
        XCTAssertNil(since(at(1, 8, 5)))
        look(at(1, 8, 5))
        XCTAssertEqual(since(at(2, 7, 5)), at(1, 20))
    }

    /// The first start of the version that has this: nothing is known of last night.
    func testTheFirstLook() {
        quietHours()
        XCTAssertNil(since(at(1, 8)))
        look(at(1, 3))
        XCTAssertEqual(since(at(1, 8)), at(0, 22), "installed in the night")
    }

    // MARK: Taps, which leave nothing behind

    func testAPauseThatRanOut() {
        look(at(0, 19))
        Quiet.pause(.threeHours, now: at(0, 20))
        XCTAssertNil(since(at(0, 22, 59)))
        XCTAssertEqual(since(at(0, 23, 30)), at(0, 20))
    }

    func testAPauseEndedByHand() {
        look(at(0, 19))
        Quiet.pause(.indefinite, now: at(0, 20))
        look(at(0, 20, 1))
        Quiet.resume(now: at(0, 22))
        XCTAssertEqual(since(at(0, 22)), at(0, 20))
        look(at(0, 22, 5))
        XCTAssertEqual(since(at(0, 22, 10)), at(0, 20))
    }

    /// "Turn alerts back on" at 3 AM. The rest of the night isn't quiet, so 7 AM is no end of anything.
    func testQuietHoursEndedByHand() {
        quietHours()
        look(at(1, 3), isOpen: true)
        Quiet.resume(now: at(1, 3, 1))
        XCTAssertEqual(since(at(1, 3, 1)), at(0, 22))
        look(at(1, 3, 1), isOpen: true)
        WhileOff.close(for: [baby], isViewOnly: { _ in false }, at: at(1, 3, 2))
        noted = saved
        XCTAssertNil(since(at(1, 3, 3)))
        XCTAssertNil(since(at(1, 8)))
        XCTAssertEqual(since(at(2, 8)), at(1, 22))
    }

    func testImOnRightAfterKim() {
        look(at(0, 21, 30))
        on("Kim", since: at(0, 22))
        look(at(1, 6))   // the first this phone hears of it
        XCTAssertNil(since(at(1, 6)))
        on("Sam", since: at(1, 6, 1))
        XCTAssertEqual(since(at(1, 6, 1)), at(0, 22))
    }

    /// His phone was woken for Kim's tap in the night, and is told of "Hand off" when he opens it.
    func testKimHandsOff() {
        look(at(0, 21, 30))
        on("Kim", since: at(0, 22))
        look(at(0, 22, 1))
        on(nil)
        XCTAssertEqual(since(at(1, 6, 30)), at(0, 22))
    }

    /// `now` on Today is up to a minute old, and the tap is not.
    func testTodayIsAMinuteBehind() {
        look(at(0, 21, 30))
        on("Kim", since: at(0, 22))
        look(at(1, 6).addingTimeInterval(20))
        on("Sam", since: at(1, 6).addingTimeInterval(40))
        XCTAssertEqual(since(at(1, 6)), at(0, 22))
    }

    // MARK: Until it was told

    private func shown(_ now: Date) {
        Prefs.defaults.set(String(decoding: try! JSONEncoder().encode(noted), as: UTF8.self), forKey: WhileOff.key)
        WhileOff.shown(for: [baby], isViewOnly: { _ in false }, at: now)
        noted = saved
    }

    func testItStaysAFewHoursFromWhenItWasSeen() {
        quietHours()
        look(at(0, 20))
        shown(at(1, 9))
        XCTAssertEqual(since(at(1, 9)), at(0, 22))
        shown(at(1, 12))
        XCTAssertEqual(since(at(1, 13)), at(0, 22), "seen again, it is no newer")
        XCTAssertNil(since(at(1, 13, 1)))
        XCTAssertEqual(since(at(2, 7)), at(1, 22), "and the next night comes up")
    }

    func testClosedItIsGone() {
        quietHours()
        look(at(0, 20))
        shown(at(1, 7, 30))
        WhileOff.close(for: [baby], isViewOnly: { _ in false }, at: at(1, 7, 31))
        noted = saved
        XCTAssertNil(since(at(1, 7, 31)))
        XCTAssertNil(since(at(1, 21)))
        XCTAssertEqual(since(at(2, 7)), at(1, 22))
    }

    /// Back at 7 and off again at 8 without a look at Mina: what Kim gave at 2 AM is still news.
    func testTwoInARowNobodyOpenedMinaBetween() throws {
        quietHours()
        try plan(("Kim", 8, 11))
        look(at(0, 20))
        look(at(1, 7, 30))
        XCTAssertEqual(since(at(1, 11)), at(0, 22))
        look(at(1, 7, 40), isOpen: true)
        XCTAssertEqual(since(at(1, 11)), at(1, 8))
    }

    func testThreeInARow() throws {
        quietHours(1, 4)
        try plan(("Kim", 13, 21))
        look(at(0, 0))
        XCTAssertEqual(since(at(1, 4)), at(0, 4), "Kim's afternoon isn't lost to the night before it")
    }

    /// Who left without "Hand off" is on for days.
    func testNoFurtherBackThanADay() {
        on("Kim", since: at(-3, 9))
        look(at(0, 9))
        on("Sam", since: at(0, 18))
        XCTAssertEqual(since(at(0, 18, 1)), at(-1, 18, 1))
        look(at(0, 18, 1))
        shown(at(0, 18, 1))
        XCTAssertEqual(since(at(0, 20)), at(-1, 18, 1), "which doesn't move while it is read")
    }

    func testAClockThatWasSetBack() {
        quietHours()
        look(at(1, 12))
        XCTAssertNil(since(at(0, 12)))
        look(at(0, 12))
        XCTAssertEqual(since(at(1, 8)), at(0, 22))
    }

    /// Each twin has her own.
    func testOnForOneOfThem() throws {
        let olivia = try logbook.createBaby(name: "Olivia", birthDate: at(-90, 0), in: context)
        noted.look(at: baby, now: at(0, 20))
        noted.look(at: olivia, now: at(0, 20))
        on("Kim", since: at(0, 22))
        noted.look(at: baby, now: at(1, 5))
        on("Sam", since: at(1, 6))
        let due = noted.due(for: [baby, olivia], now: at(1, 6, 5))
        XCTAssertEqual(due?.ended.keys.map { $0 }, [try XCTUnwrap(baby.id)])
        XCTAssertEqual(due?.since, at(0, 22))
    }

    // MARK: Whoever has just come in

    private func due(_ now: Date, isViewOnly: Bool = false) -> WhileOff.Due? { noted.due(for: [baby], isShared: { _ in true }, isViewOnly: { _ in isViewOnly }, now: now) }
    private func joined(_ date: Date) { Prefs.defaults.set(date.timeIntervalSince1970, forKey: Invite.joinedKey) }

    func testASitterWhoHasJustJoined() {
        joined(at(0, 18))
        look(at(0, 18))
        XCTAssertEqual(due(at(0, 18, 1))?.since, at(-1, 18, 1))
        XCTAssertNil(since(at(0, 18, 1)), "nothing for the sitter's own child")
        shown(at(0, 18, 1))
        XCTAssertEqual(due(at(0, 19))?.since, at(-1, 18, 1))
        XCTAssertNil(due(at(0, 22, 2)))
        XCTAssertNil(due(at(1, 9)))
    }

    /// Kim is on until the door closes behind her. By then the sitter has read the day before.
    func testASitterWhoTakesOverLater() {
        on("Kim", since: at(0, 9))
        joined(at(0, 18))
        look(at(0, 18))
        XCTAssertEqual(due(at(0, 18, 1))?.since, at(-1, 18, 1), "also while Kim is on")
        shown(at(0, 18, 1))
        WhileOff.close(for: [baby], isViewOnly: { _ in false }, at: at(0, 18, 2))
        noted = saved
        XCTAssertNil(due(at(0, 18, 3)))
        on("Sam", since: at(0, 19))
        XCTAssertEqual(due(at(0, 19))?.since, at(0, 18, 2), "only what is new since")
        XCTAssertEqual(due(at(0, 19))?.before[baby.id!], at(0, 18, 2))
    }

    /// A grandparent's phone that can only look has no "I'm on", and somebody else may be on for days.
    func testAPhoneThatCanOnlyLook() throws {
        on("Kim", since: at(-3, 9))
        quietHours()
        noted.look(at: baby, isViewOnly: true, now: at(0, 20))
        XCTAssertNil(due(at(0, 21), isViewOnly: true))
        XCTAssertEqual(due(at(1, 8), isViewOnly: true)?.since, at(0, 22))
        XCTAssertNil(due(at(1, 8)), "with one that logs, Kim is still on")
        Quiet.hoursOn = false
        on(nil)
        try plan(("Kim", 18, 6))
        noted = WhileOff()
        noted.look(at: baby, isViewOnly: true, now: at(0, 12))
        XCTAssertEqual(due(at(1, 8), isViewOnly: true)?.since, at(0, 18), "the schedule says when nobody is on")
    }

    /// However seldom Mina gets to look, the hours and shifts come to the same.
    func testLookingRarelyOrEveryTenMinutes() throws {
        var dice = SystemRandomNumberGenerator()
        for _ in 0..<60 {
            let hours = (0..<6).map { _ in Int.random(in: 0...23, using: &dice) }
            Quiet.hoursOn = Bool.random(using: &dice)
            (Quiet.hoursStart, Quiet.hoursEnd) = (hours[0] * 60, hours[1] * 60)
            try plan(("Kim", hours[2], hours[3]), ("Sam", hours[4], hours[5]))
            var often = WhileOff(), rarely = WhileOff()
            often.look(at: baby, now: at(0, 0))
            rarely.look(at: baby, now: at(0, 0))
            for minutes in stride(from: 10, through: 2 * 24 * 60, by: 10) {
                let now = at(0, 0).addingTimeInterval(Double(minutes) * 60)
                often.look(at: baby, now: now)
                if Int.random(in: 0..<40, using: &dice) == 0 { rarely.look(at: baby, now: now) }
                let one = often.due(for: [baby], now: now), other = rarely.due(for: [baby], now: now)
                XCTAssertEqual(one?.since, other?.since, "\(hours), quiet \(Quiet.hoursOn), \(now)")
                XCTAssertEqual(one?.ended, other?.ended, "\(hours), quiet \(Quiet.hoursOn), \(now)")
                if one != other { return }
            }
        }
    }
}
