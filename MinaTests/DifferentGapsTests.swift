import XCTest
@testable import Mina

/// "Ring after" is each phone's own. Sam, on until 2:00, has 4 hours, and Kim, on
/// from then, has 2. She is fed at 23:30: by Kim's phone she is due at 1:30, in
/// Sam's shift, and by Sam's at 3:30, in Kim's. Each leaves her to the other.
@MainActor
final class DifferentGapsTests: XCTestCase {
    private var before: [String: Any] = [:]
    private enum Parent { case sam, kim }
    private var sams: SimulatedPhone!, kims: SimulatedPhone!

    override func setUp() async throws {
        before = SimulatedPhone.settings()
        (sams, kims) = (try SimulatedPhone("Sam"), try SimulatedPhone("Kim"))
    }
    override func tearDown() async throws {
        SimulatedPhone.restore(before)
        (sams, kims) = (nil, nil)
    }

    /// Minutes from midnight.
    private func at(_ minute: Int) -> Date {
        Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000)).addingTimeInterval(Double(minute) * 60)
    }

    private func night(sam: Int, kim: Int, fed: Int = -30, by parent: Parent = .sam) async throws {
        (sams.gapMinutes, kims.gapMinutes) = (sam, kim)
        try SimulatedPhone.startTheNight(sams, kims, kinds: [.alarm, .alarm], scheduled: true, evening: at(fed - 240))
        let phone = try XCTUnwrap(parent == .sam ? sams : kims), other = try XCTUnwrap(phone === sams ? kims : sams)
        try await phone.bottle(at(fed), at: at(fed + 5))
        try await other.hears(from: phone, at: at(fed + 6))
    }

    func testPredictedCanLeaveTheFeedToTheNextShiftBeyondFourHours() async throws {
        let fed = -150
        (sams.gapMinutes, kims.gapMinutes) = (0, 120)
        try SimulatedPhone.startTheNight(sams, kims, kinds: [.alarm, .alarm], scheduled: true, evening: at(fed - 360))
        for phone in [sams!, kims!] { phone.baby.birthDate = at(fed - 40 * 1440) }
        // Sam's corrections haven't reached Kim. Only Sam predicts six hours.
        for (index, entry) in try sams.context.fetch(LogEntry.request()).enumerated() {
            entry.startedAt = at(fed - (index + 1) * 360)
        }
        try await sams.bottle(at(fed), at: at(fed + 5))
        try await kims.hears(from: sams, at: at(fed + 6))
        XCTAssertEqual(Array(sams.alarms.values), [at(240)], "six hours plus the backup delay")
        XCTAssertEqual(Array(kims.alarms.values), [at(150)], "half an hour into Kim's shift")
    }

    func testOnlyKimKnowsSheIsUnderBirthWeightAtTheHandover() async throws {
        let fed = -150
        try SimulatedPhone.startTheNight(sams, kims, kinds: [.alarm, .alarm], scheduled: true, evening: at(fed - 360))
        for phone in [sams!, kims!] {
            phone.gapMinutes = 0
            phone.baby.birthDate = at(fed - 21 * 1440)
            for (index, entry) in try phone.context.fetch(LogEntry.request()).enumerated() {
                entry.startedAt = at(fed - (index + 1) * 360)
            }
        }
        for (days, grams) in [(21, 3500.0), (2, 3300.0)] {
            var weight = EntryDraft(kind: .growth, startedAt: at(fed - days * 1440))
            weight.weightGrams = grams
            try kims.logbook.add(weight, to: kims.baby, in: kims.context)
        }
        let before = (Quiet.hoursOn, Quiet.hoursStart, Quiet.hoursEnd)
        defer { (Quiet.hoursOn, Quiet.hoursStart, Quiet.hoursEnd) = before }
        (Quiet.hoursOn, Quiet.hoursStart, Quiet.hoursEnd) = (true, 225, 420)
        try await sams.bottle(at(fed), at: at(fed + 5))
        XCTAssertTrue(sams.alarms.isEmpty, "Sam's 04:00 backup is quiet")
        Quiet.hoursOn = false
        try await kims.hears(from: sams, at: at(fed + 6))
        let outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: kims.logbook, in: kims.context, now: at(fed + 6)))
        XCTAssertEqual(outlook.alarm.due, at(90), "Kim still predicts four hours")
        XCTAssertEqual(Array(kims.alarms.values), [at(150)])
        kims.kind = .reminder
        try await kims.refresh(at(fed + 7))
        XCTAssertEqual(kims.reminder, at(150))
    }

    func testThePhoneThatIsOnNextAsks() async throws {
        try await night(sam: 240, kim: 120)
        XCTAssertEqual(Array(sams.alarms.values), [at(4 * 60)], "for Kim's shift")
        XCTAssertEqual(Array(kims.alarms.values), [at(2 * 60 + 30)], "nobody rang before 4:00")
        try await kims.refresh(at(2 * 60 + 5))
        XCTAssertEqual(Array(kims.alarms.values), [at(2 * 60 + 30)], "Kim's shift has begun")
    }

    /// Every pair of settings, with a feed at any time of the night: half an hour is
    /// the longest she waits after she is due by the phone that is on.
    func testWhateverTheTwoAreSetTo() async throws {
        let gaps = FeedAlarm.gaps.map(\.minutes).filter { $0 > 0 }
        XCTAssertEqual(gaps.count, 5)
        for sam in gaps { for kim in gaps { for fed in stride(from: -235, through: 125, by: 30) {
            try await night(sam: sam, kim: kim, fed: fed)
            // Sam's shift ends at 120.
            let due = try XCTUnwrap((fed...).first { $0 >= fed + ($0 < 120 ? sam : kim) })
            let rings = [sams!, kims!].flatMap(\.alarms.values).min()
            XCTAssertLessThanOrEqual(try XCTUnwrap(rings), at(due + 30), "\(sam) and \(kim), fed at \(fed)")
        } } }
    }

    /// By then it is Kim's shift, and the reminder said "It's Sam's shift".
    func testTheReminderKnowsWhoseShiftItIs() async throws {
        try SimulatedPhone.startTheNight(sams, kims, kinds: [.alarm, .reminder], scheduled: true, evening: at(-260))
        try await sams.bottle(at(-80), at: at(-75))
        try await kims.hears(from: sams, at: at(-74))
        XCTAssertEqual(kims.reminder, at(150))
        let body = try await kims.use {
            let outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: kims.logbook, in: kims.context, now: at(-70)))
            return try XCTUnwrap(Reminders.feedRequest(for: outlook, alarmRings: false, now: at(-70))).content.body
        }
        XCTAssertTrue(body.hasPrefix("It was Sam's shift, and she was probably due at \(Format.time(at(100)))."), body)
    }

    /// Set already, an earlier one stays: Kim logged the feed, and Sam logs it too.
    func testABackupThatIsSetIsNotPutOff() async throws {
        try await night(sam: 180, kim: 180, fed: -70, by: .kim)
        XCTAssertEqual(Array(kims.alarms.values), [at(110 + 30)])
        try await sams.bottle(at(-67), at: at(60))
        try await kims.hears(from: sams, at: at(61))
        XCTAssertEqual(Array(kims.alarms.values), [at(113 + 30)], "and not half an hour into Kim's shift")
    }

    /// On most nights both have three hours, and Sam's phone rang on time.
    func testNotOnceItIsLogged() async throws {
        try await night(sam: 180, kim: 180, fed: -80)
        XCTAssertEqual(Array(sams.alarms.values), [at(100)])
        try await sams.bottle(at(105), at: at(130))
        try await kims.hears(from: sams, at: at(131))
        XCTAssertEqual(Array(kims.alarms.values), [at(105 + 180)], "Kim sleeps on")
    }

    /// Due earlier than that, she is due in Sam's shift whatever Sam's phone is set to.
    func testNotForAFeedThatIsSamsAnyway() async throws {
        try await night(sam: 240, kim: 120, fed: -130)
        XCTAssertEqual(Array(sams.alarms.values), [at(110)])
        XCTAssertEqual(kims.alarms.count, 0)
    }

    /// Kim's phone backs up its own feeds as before.
    func testAFeedKimLoggedIsAsBefore() async throws {
        try await night(sam: 240, kim: 120, fed: -40, by: .kim)
        XCTAssertEqual(Array(kims.alarms.values), [at(80 + 30)])
    }
}
