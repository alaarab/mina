import CoreData
import XCTest
@testable import Mina

/// One night on both parents' phones, each with its own log, settings and
/// alarms. iCloud carries nothing from one to the other unless the test says so:
/// iOS wakes Mina for it when it sees fit, and not at all after a force-quit.
/// However that goes, a feed that comes due has to ring on one of them, at the
/// latest `FeedAlarmPlan.backupDelay` afterwards.
///
/// Sam is on from 9 PM to 2 AM and Kim until 7, or there is no schedule.
@MainActor
final class BothPhonesAlarmTests: XCTestCase {
    private typealias Phone = SimulatedPhone

    private var sams: Phone!
    private var kims: Phone!
    private var before: [String: Any] = [:]

    override func setUp() async throws {
        before = Phone.settings()
        try startTheNight()
    }

    private func startTheNight(_ kind: Phone.Kind = .alarm, scheduled: Bool = true) throws {
        (sams, kims) = (try Phone("Sam"), try Phone("Kim"))
        try Phone.startTheNight(sams, kims, kinds: [kind, kind], scheduled: scheduled, evening: yesterday(21, 30))
    }

    /// Nobody has claimed the time after 2 AM.
    private func onlySamsShift() throws {
        let block = ShiftBlock(name: "Sam", deviceID: sams.deviceID, startMinute: 21 * 60, endMinute: 2 * 60)
        for phone in [sams!, kims!] { phone.baby.shiftsJSON = String(data: try JSONEncoder().encode([block]), encoding: .utf8) }
    }

    override func tearDown() async throws {
        Phone.restore(before)
        sams = nil
        kims = nil
    }

    private func at(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    private func yesterday(_ hour: Int, _ minute: Int) -> Date { at(hour, minute).addingTimeInterval(-86_400) }

    private func assertRings(for due: Date, _ message: String, line: UInt = #line) {
        let latest = due.addingTimeInterval(FeedAlarmPlan.backupDelay)
        for phone in [sams!, kims!] { phone.pass(latest) }
        XCTAssertTrue((sams.rang + kims.rang).contains { $0 >= due && $0 <= latest }, message, line: line)
    }

    // MARK: Around the handover

    func testAFeedOnEitherSideOfTheHandoverRingsOnThePhoneThatKnowsOfIt() async throws {
        for (hour, minute) in [(1, 55), (2, 0), (2, 5)] {
            try startTheNight()
            try await sams.bottle(at(hour, minute), at: at(2, 15))
            assertRings(for: at(hour + 3, minute), "Sam's bottle at \(Format.time(at(hour, minute))), and Kim's phone was never told")
        }
    }

    // MARK: "I'm on" and "Hand off"

    func testImOnTappedBeforeTheFeedDoesNotMeanThePartnersPhoneKnowsOfIt() async throws {
        try await kims.takeOver(at(0, 0))
        try await sams.hears(from: kims, at: at(0, 1))
        try await sams.bottle(at(0, 30), at: at(0, 40))
        assertRings(for: at(3, 30), "Kim's phone was never told")
    }

    /// Sam got up for it, saw that it's Kim's turn, and went back to bed.
    func testHandingOffAnAlarmThatWasJustStopped() async throws {
        try await sams.takeOver(at(0, 0))
        try await sams.bottle(at(0, 30), at: at(0, 40))
        try await kims.hears(from: sams, at: at(0, 41))
        try await sams.stop(at(3, 31))
        sams.rang = []   // that one woke Sam, not Kim
        try await sams.handOff(at(3, 32))
        try await kims.hears(from: sams, at: at(3, 33))
        assertRings(for: at(3, 30), "Kim is on, her phone knows of the feed and of the handover")
    }

    /// Her blocks do, by name. Today says "Kim is on" on the new phone too.
    func testImOnFollowsAParentToANewPhone() async throws {
        try await kims.takeOver(at(0, 0))
        try await sams.hears(from: kims, at: at(0, 1))
        kims.deviceID = "kims-new-phone"
        try await sams.bottle(at(0, 30), at: at(0, 40))
        try await kims.hears(from: sams, at: at(0, 41))
        assertRings(for: at(3, 30), "both phones know everything")
    }

    // MARK: Without a schedule

    private func minutes(_ phone: Phone, until now: Date) -> [String] {
        phone.pass(now)
        return phone.rang.filter { $0 >= at(3, 0) }.sorted().map(Format.time)
    }

    private func rings(_ times: (Int, Int)...) -> [String] { times.map { Format.time(at($0.0, $0.1)) } }

    /// Sam is on from 1:00, was woken at 3:30, and hands off at `off`.
    private func samHandsOff(_ kind: Phone.Kind, scheduled: Bool, off: Date) async throws {
        try startTheNight(kind, scheduled: scheduled)
        try await sams.bottle(at(0, 30), at: at(0, 40))
        try await sams.takeOver(at(1, 0))
        try await kims.hears(from: sams, at: at(1, 1))
        try await sams.stop(at(3, 31))
        try await sams.handOff(off)
    }

    func testHandingOffAfterItRangLeavesABackupWithOrWithoutASchedule() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            for scheduled in [true, false] {
                let night = "\(kind), \(scheduled ? "a schedule" : "no schedule")"
                try await samHandsOff(kind, scheduled: scheduled, off: at(3, 32))
                try await sams.refresh(at(3, 45))
                XCTAssertEqual(minutes(sams, until: at(4, 1)), rings((3, 30), (4, 0)), "\(night): Kim's phone was never told")
                try await sams.stop(at(4, 1))
                for now in [at(4, 2), at(4, 20)] { try await sams.refresh(now) }
                XCTAssertEqual(minutes(sams, until: at(5, 30)), rings((3, 30), (4, 0)), "\(night): stopped for good")

                try await samHandsOff(kind, scheduled: scheduled, off: at(4, 5))
                try await sams.refresh(at(4, 20))
                XCTAssertEqual(minutes(sams, until: at(5, 30)), rings((3, 30), (4, 35)), "\(night): half an hour from the hand-off")

                try await samHandsOff(kind, scheduled: scheduled, off: at(4, 31))
                XCTAssertEqual(minutes(sams, until: at(5, 30)), rings((3, 30)), "\(night): an hour later nobody is rung for it")

                try await samHandsOff(kind, scheduled: scheduled, off: at(3, 32))
                try await kims.hears(from: sams, at: at(3, 33))
                XCTAssertEqual(minutes(kims, until: at(3, 40)), rings((3, 35)), "\(night): she was told")
                try await kims.bottle(at(3, 38), at: at(3, 50))
                try await sams.hears(from: kims, at: at(3, 51))
                XCTAssertEqual(minutes(sams, until: at(5, 30)), rings((3, 30)), "\(night): and fed her")
            }
        }
    }

    /// She came due in Sam's own block, which was over by the time Sam handed off.
    func testHandingOffAfterOnesOwnShiftLeavesABackup() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            for (off, backup, isKimsShift) in [(10, at(2, 20), true), (24, at(2, 54), true), (10, at(2, 20), false)] {
                (sams, kims) = (try Phone("Sam"), try Phone("Kim"))
                try Phone.startTheNight(sams, kims, kinds: [kind, kind], scheduled: true, evening: yesterday(19, 50))
                if !isKimsShift { try onlySamsShift() }
                try await sams.bottle(yesterday(22, 50), at: yesterday(23, 0))
                try await sams.takeOver(at(1, 6))
                try await sams.stop(at(1, 51))
                try await sams.handOff(at(2, off))
                sams.pass(at(4, 0))
                XCTAssertEqual(sams.rang, [at(1, 50), backup], "\(kind), handed off at 2:\(off), \(isKimsShift ? "Kim" : "nobody") on")
            }
        }
    }

    /// Kim's feed in Kim's shift, which Sam took for a while. Kim's phone
    /// hasn't heard that it is over.
    func testHandingBackThePartnersOwnFeedLeavesABackup() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            for (off, backup) in [(10, at(5, 35)), (43, at(6, 13))] {
                (sams, kims) = (try Phone("Sam"), try Phone("Kim"))
                try Phone.startTheNight(sams, kims, kinds: [kind, kind], scheduled: true, evening: yesterday(23, 5))
                try await kims.bottle(at(2, 5), at: at(2, 15))
                try await sams.hears(from: kims, at: at(2, 16))
                try await sams.takeOver(at(3, 56))
                try await sams.stop(at(5, 6))
                try await sams.handOff(at(5, off))
                try await sams.refresh(at(5, off + 5))
                sams.pass(at(8, 0))
                XCTAssertEqual(sams.rang, [at(5, 5), backup], "\(kind), handed off at 5:\(off)")
            }
        }
    }

    /// It rang at 3:30, and by the corrected time she is due at 3:36: that is still
    /// ahead when Sam hands off, but this phone won't ring for it a second time.
    func testHandingOffJustBeforeTheCorrectedTimeLeavesABackup() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            for scheduled in [true, false] {
                try startTheNight(kind, scheduled: scheduled)
                let id = try await sams.bottle(at(0, 30), at: at(0, 40))
                try await sams.takeOver(at(1, 0))
                try await sams.stop(at(3, 31))
                try await sams.correct(id, to: at(0, 36), at: at(3, 32))
                try await sams.handOff(at(3, 33))
                XCTAssertEqual(minutes(sams, until: at(6, 0)), rings((3, 30), (4, 6)), "\(kind), \(scheduled)")
            }
        }
    }

    func testHandingOffASnoozedAlarmTakesTheSnoozeAway() async throws {
        try startTheNight(scheduled: false)
        try await sams.bottle(at(0, 30), at: at(0, 40))
        try await sams.takeOver(at(1, 0))
        try await sams.handOff(at(3, 33))
        XCTAssertEqual(Array(sams.alarms.values), [at(4, 0)])
    }

    func testHandingOffBeforeSheIsDueRingsBothOnce() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            try startTheNight(kind, scheduled: false)
            try await sams.bottle(at(0, 30), at: at(0, 40))
            try await sams.takeOver(at(1, 0))
            try await kims.hears(from: sams, at: at(1, 1))
            try await sams.handOff(at(2, 0))
            try await kims.hears(from: sams, at: at(2, 1))
            for phone in [sams!, kims!] {
                try await phone.stop(at(3, 31))
                for now in [at(3, 32), at(4, 5)] { try await phone.refresh(now) }
                XCTAssertEqual(minutes(phone, until: at(5, 30)), rings((3, 30)), "\(kind), \(phone.name)")
            }
        }
    }

    /// Sam's new phone, with the log and "I'm on" from the old one.
    func testAnOldPhoneOfTheSameParentIsNobodyToBackUp() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            try startTheNight(kind, scheduled: false)
            for entry in try sams.context.fetch(LogEntry.request()) { (entry.deviceID, entry.loggedBy) = ("sams-old-phone", "Sam") }
            try await sams.bottle(at(0, 30), at: at(0, 40))
            try await sams.takeOver(at(1, 0))
            try await sams.stop(at(3, 31))
            try await sams.handOff(at(3, 32))
            XCTAssertEqual(minutes(sams, until: at(5, 30)), rings((3, 30)))
        }
    }

    // MARK: Twice for one feed

    func testABackupThatWokeKimIsHersToAnswer() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            try startTheNight(kind, scheduled: false)
            try await sams.takeOver(at(0, 0))
            try await kims.hears(from: sams, at: at(0, 1))
            try await kims.bottle(at(0, 30), at: at(0, 40))
            try await kims.stop(at(4, 1))
            try await kims.refresh(at(4, 2))
            try await sams.handOff(at(4, 5))
            try await kims.hears(from: sams, at: at(4, 6))
            XCTAssertEqual(minutes(kims, until: at(5, 30)), rings((4, 0)), "\(kind): not again at 4:08")
        }
    }

    /// Sam corrects the time of a feed that has already rung on Kim's phone.
    func testACorrectedTimeDoesNotRingAgainForAFeedAlreadyDue() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            for (corrected, again) in [(at(0, 25), []), (at(0, 35), []), (at(0, 5), []), (at(1, 30), [(4, 30)])] as [(Date, [(Int, Int)])] {
                try startTheNight(kind, scheduled: false)
                let feed = try await sams.bottle(at(0, 30), at: at(0, 40))
                try await kims.hears(from: sams, at: at(0, 41))
                try await kims.stop(at(3, 31))
                try await sams.correct(feed, to: corrected, at: at(3, 39))
                for now in [at(3, 40), at(3, 41)] { try await kims.hears(from: sams, at: now) }
                XCTAssertEqual(minutes(kims, until: at(5, 30)), rings((3, 30)) + again.map { Format.time(at($0.0, $0.1)) }, "\(kind): fed at \(Format.time(corrected))")
            }
        }
    }

    /// A few minutes either way can make it a feed of the other's shift. Nobody
    /// handed anything over, and the parent it woke is still the one it woke.
    func testATimeCorrectedAcrossTheHandoverDoesNotRingAgain() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            // Fed at 10:55 PM it comes due in Sam's shift, and at 11:03 in Kim's.
            for (logged, corrected, isKimsShift) in [((22, 55), (23, 3), true), ((22, 55), (23, 3), false), ((23, 3), (22, 55), true)] {
                (sams, kims) = (try Phone("Sam"), try Phone("Kim"))
                try Phone.startTheNight(sams, kims, kinds: [kind, kind], scheduled: true, evening: yesterday(19, 55))
                if !isKimsShift { try onlySamsShift() }
                let first = yesterday(logged.0, logged.1), second = yesterday(corrected.0, corrected.1)
                let (woken, other): (Phone, Phone) = first < second ? (sams, kims) : (kims, sams)
                let id = try await sams.bottle(first, at: yesterday(23, 5))
                try await kims.hears(from: sams, at: yesterday(23, 6))
                try await woken.stop(first.addingTimeInterval(3 * 3600 + 60))
                for (minute, fed) in [(10, second), (20, first), (30, second)] {
                    try await other.correct(id, to: fed, at: at(2, minute))
                    try await woken.hears(from: other, at: at(2, minute + 1))
                }
                woken.pass(at(4, 0))
                XCTAssertEqual(woken.rang.map(Format.time), [Format.time(first.addingTimeInterval(3 * 3600))], "\(kind), \(woken.name)'s, \(isKimsShift ? "Kim" : "nobody") on after 2")
            }
        }
    }

    /// Fed earlier than was logged, or later but still due by the time it rang:
    /// the parent it woke has seen to that already.
    func testAStoppedAlarmRingsAgainOnlyIfSheWasNotDueYet() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            for scheduled in [true, false] {
                try startTheNight(kind, scheduled: scheduled)
                var id = try await sams.bottle(at(0, 30), at: at(0, 40))
                try await kims.hears(from: sams, at: at(0, 41))
                try await kims.stop(at(3, 31))
                try await sams.correct(id, to: at(0, 5), at: at(3, 50))
                try await kims.hears(from: sams, at: at(3, 51))
                try await sams.bottle(at(0, 33), at: at(4, 0))
                try await kims.hears(from: sams, at: at(4, 1))
                XCTAssertEqual(minutes(kims, until: at(6, 0)), rings((3, 30)), "\(kind), \(scheduled): fed earlier")

                // The backup comes at 4:35, when she has been due since 4:26.
                try startTheNight(kind, scheduled: scheduled)
                try await sams.takeOver(at(3, 23))
                id = try await sams.bottle(at(0, 30), at: at(3, 35))
                try await sams.handOff(at(4, 5))
                try await sams.stop(at(4, 36))
                try await sams.correct(id, to: at(1, 26), at: at(4, 49))
                XCTAssertEqual(minutes(sams, until: at(6, 0)), rings((4, 35)), "\(kind), \(scheduled): fed later")

                // Kim fed her as well, and iCloud only says so now. A feed that
                // comes due after that rings.
                try await kims.bottle(at(1, 30), at: at(1, 40))
                try await sams.hears(from: kims, at: at(5, 0))
                XCTAssertEqual(minutes(sams, until: at(6, 0)), rings((4, 35)), "\(kind), \(scheduled): fed by Kim")
                try await sams.bottle(at(5, 10), at: at(5, 20))
                XCTAssertEqual(minutes(sams, until: at(9, 0)).count, 2, "\(kind), \(scheduled): fed again")
            }
        }
    }

    func testATimeCorrectedAcrossTheHandoverLeavesTheSnooze() async throws {
        let id = try await sams.bottle(yesterday(22, 55), at: yesterday(23, 0))
        try await kims.hears(from: sams, at: yesterday(23, 1))
        sams.pass(at(1, 55))
        sams.snooze(at(1, 56))
        try await kims.correct(id, to: yesterday(23, 3), at: at(1, 58))
        try await sams.hears(from: kims, at: at(1, 59))
        sams.pass(at(4, 0))
        XCTAssertEqual(sams.rang, [at(1, 55)])
        XCTAssertEqual(sams.rangAfterSnooze, [at(2, 6)])
    }

    /// Corrected before it rang, to a time that has already gone by.
    func testACorrectedTimeThatHasPassedRingsSoon() async throws {
        try startTheNight(scheduled: false)
        let feed = try await sams.bottle(at(0, 30), at: at(0, 40))
        try await kims.hears(from: sams, at: at(0, 41))
        try await sams.correct(feed, to: at(0, 0), at: at(3, 5))
        try await kims.hears(from: sams, at: at(3, 6))
        XCTAssertEqual(minutes(kims, until: at(5, 30)), rings((3, 8)))
    }

    func testAFeedBothParentsLoggedRingsOnce() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            try startTheNight(kind, scheduled: false)
            try await sams.bottle(at(0, 30), at: at(0, 40))
            try await kims.bottle(at(0, 33), at: at(0, 45))
            try await sams.stop(at(3, 31))
            try await sams.hears(from: kims, at: at(3, 35))
            XCTAssertEqual(minutes(sams, until: at(5, 30)), rings((3, 30)))
        }
    }

    func testCorrectingTheTimeAfterHandingOffKeepsTheBackup() async throws {
        for scheduled in [true, false] {
            try startTheNight(scheduled: scheduled)
            let feed = try await sams.bottle(at(0, 30), at: at(0, 40))
            try await sams.takeOver(at(1, 0))
            try await sams.stop(at(3, 31))
            try await sams.handOff(at(3, 32))
            try await sams.correct(feed, to: at(0, 5), at: at(3, 39))
            XCTAssertEqual(minutes(sams, until: at(5, 30)), rings((3, 30), (4, 0)))
        }
    }
}
