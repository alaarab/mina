import CoreData
import XCTest
@testable import Mina

/// One night on both parents' phones, each with its own log, settings and
/// alarms. iCloud carries nothing from one to the other unless the test says so:
/// iOS wakes Mina for it when it sees fit, and not at all after a force-quit.
/// However that goes, a feed that comes due has to ring on one of them, at the
/// latest `FeedAlarmPlan.backupDelay` afterwards.
///
/// Ala is on from 9 PM to 2 AM and Kiley until 7, or there is no schedule.
@MainActor
final class BothPhonesAlarmTests: XCTestCase {
    private typealias Phone = SimulatedPhone

    private var alas: Phone!
    private var kileys: Phone!
    private var before: [String: Any] = [:]

    override func setUp() async throws {
        before = Phone.settings()
        try startTheNight()
    }

    private func startTheNight(_ kind: Phone.Kind = .alarm, scheduled: Bool = true) throws {
        (alas, kileys) = (try Phone("Ala"), try Phone("Kiley"))
        try Phone.startTheNight(alas, kileys, kinds: [kind, kind], scheduled: scheduled, evening: yesterday(21, 30))
    }

    /// Nobody has claimed the time after 2 AM.
    private func onlyAlasShift() throws {
        let block = ShiftBlock(name: "Ala", deviceID: alas.deviceID, startMinute: 21 * 60, endMinute: 2 * 60)
        for phone in [alas!, kileys!] { phone.baby.shiftsJSON = String(data: try JSONEncoder().encode([block]), encoding: .utf8) }
    }

    override func tearDown() async throws {
        Phone.restore(before)
        alas = nil
        kileys = nil
    }

    private func at(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    private func yesterday(_ hour: Int, _ minute: Int) -> Date { at(hour, minute).addingTimeInterval(-86_400) }

    private func assertRings(for due: Date, _ message: String, line: UInt = #line) {
        let latest = due.addingTimeInterval(FeedAlarmPlan.backupDelay)
        for phone in [alas!, kileys!] { phone.pass(latest) }
        XCTAssertTrue((alas.rang + kileys.rang).contains { $0 >= due && $0 <= latest }, message, line: line)
    }

    // MARK: Around the handover

    func testAFeedOnEitherSideOfTheHandoverRingsOnThePhoneThatKnowsOfIt() async throws {
        for (hour, minute) in [(1, 55), (2, 0), (2, 5)] {
            try startTheNight()
            try await alas.bottle(at(hour, minute), at: at(2, 15))
            assertRings(for: at(hour + 3, minute), "Ala's bottle at \(Format.time(at(hour, minute))), and Kiley's phone was never told")
        }
    }

    // MARK: "I'm on" and "Hand off"

    func testImOnTappedBeforeTheFeedDoesNotMeanThePartnersPhoneKnowsOfIt() async throws {
        try await kileys.takeOver(at(0, 0))
        try await alas.hears(from: kileys, at: at(0, 1))
        try await alas.bottle(at(0, 30), at: at(0, 40))
        assertRings(for: at(3, 30), "Kiley's phone was never told")
    }

    /// Ala got up for it, saw that it's Kiley's turn, and went back to bed.
    func testHandingOffAnAlarmThatWasJustStopped() async throws {
        try await alas.takeOver(at(0, 0))
        try await alas.bottle(at(0, 30), at: at(0, 40))
        try await kileys.hears(from: alas, at: at(0, 41))
        try await alas.stop(at(3, 31))
        alas.rang = []   // that one woke Ala, not Kiley
        try await alas.handOff(at(3, 32))
        try await kileys.hears(from: alas, at: at(3, 33))
        assertRings(for: at(3, 30), "Kiley is on, her phone knows of the feed and of the handover")
    }

    /// Her blocks do, by name. Today says "Kiley is on" on the new phone too.
    func testImOnFollowsAParentToANewPhone() async throws {
        try await kileys.takeOver(at(0, 0))
        try await alas.hears(from: kileys, at: at(0, 1))
        kileys.deviceID = "kileys-new-phone"
        try await alas.bottle(at(0, 30), at: at(0, 40))
        try await kileys.hears(from: alas, at: at(0, 41))
        assertRings(for: at(3, 30), "both phones know everything")
    }

    // MARK: Without a schedule

    private func minutes(_ phone: Phone, until now: Date) -> [String] {
        phone.pass(now)
        return phone.rang.filter { $0 >= at(3, 0) }.sorted().map(Format.time)
    }

    private func rings(_ times: (Int, Int)...) -> [String] { times.map { Format.time(at($0.0, $0.1)) } }

    /// Ala is on from 1:00, was woken at 3:30, and hands off at `off`.
    private func alaHandsOff(_ kind: Phone.Kind, scheduled: Bool, off: Date) async throws {
        try startTheNight(kind, scheduled: scheduled)
        try await alas.bottle(at(0, 30), at: at(0, 40))
        try await alas.takeOver(at(1, 0))
        try await kileys.hears(from: alas, at: at(1, 1))
        try await alas.stop(at(3, 31))
        try await alas.handOff(off)
    }

    func testHandingOffAfterItRangLeavesABackupWithOrWithoutASchedule() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            for scheduled in [true, false] {
                let night = "\(kind), \(scheduled ? "a schedule" : "no schedule")"
                try await alaHandsOff(kind, scheduled: scheduled, off: at(3, 32))
                try await alas.refresh(at(3, 45))
                XCTAssertEqual(minutes(alas, until: at(4, 1)), rings((3, 30), (4, 0)), "\(night): Kiley's phone was never told")
                try await alas.stop(at(4, 1))
                for now in [at(4, 2), at(4, 20)] { try await alas.refresh(now) }
                XCTAssertEqual(minutes(alas, until: at(5, 30)), rings((3, 30), (4, 0)), "\(night): stopped for good")

                try await alaHandsOff(kind, scheduled: scheduled, off: at(4, 5))
                try await alas.refresh(at(4, 20))
                XCTAssertEqual(minutes(alas, until: at(5, 30)), rings((3, 30), (4, 35)), "\(night): half an hour from the hand-off")

                try await alaHandsOff(kind, scheduled: scheduled, off: at(4, 31))
                XCTAssertEqual(minutes(alas, until: at(5, 30)), rings((3, 30)), "\(night): an hour later nobody is rung for it")

                try await alaHandsOff(kind, scheduled: scheduled, off: at(3, 32))
                try await kileys.hears(from: alas, at: at(3, 33))
                XCTAssertEqual(minutes(kileys, until: at(3, 40)), rings((3, 35)), "\(night): she was told")
                try await kileys.bottle(at(3, 38), at: at(3, 50))
                try await alas.hears(from: kileys, at: at(3, 51))
                XCTAssertEqual(minutes(alas, until: at(5, 30)), rings((3, 30)), "\(night): and fed her")
            }
        }
    }

    /// She came due in Ala's own block, which was over by the time Ala handed off.
    func testHandingOffAfterOnesOwnShiftLeavesABackup() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            for (off, backup, isKileysShift) in [(10, at(2, 20), true), (24, at(2, 54), true), (10, at(2, 20), false)] {
                (alas, kileys) = (try Phone("Ala"), try Phone("Kiley"))
                try Phone.startTheNight(alas, kileys, kinds: [kind, kind], scheduled: true, evening: yesterday(19, 50))
                if !isKileysShift { try onlyAlasShift() }
                try await alas.bottle(yesterday(22, 50), at: yesterday(23, 0))
                try await alas.takeOver(at(1, 6))
                try await alas.stop(at(1, 51))
                try await alas.handOff(at(2, off))
                alas.pass(at(4, 0))
                XCTAssertEqual(alas.rang, [at(1, 50), backup], "\(kind), handed off at 2:\(off), \(isKileysShift ? "Kiley" : "nobody") on")
            }
        }
    }

    /// Kiley's feed in Kiley's shift, which Ala took for a while. Kiley's phone
    /// hasn't heard that it is over.
    func testHandingBackThePartnersOwnFeedLeavesABackup() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            for (off, backup) in [(10, at(5, 35)), (43, at(6, 13))] {
                (alas, kileys) = (try Phone("Ala"), try Phone("Kiley"))
                try Phone.startTheNight(alas, kileys, kinds: [kind, kind], scheduled: true, evening: yesterday(23, 5))
                try await kileys.bottle(at(2, 5), at: at(2, 15))
                try await alas.hears(from: kileys, at: at(2, 16))
                try await alas.takeOver(at(3, 56))
                try await alas.stop(at(5, 6))
                try await alas.handOff(at(5, off))
                try await alas.refresh(at(5, off + 5))
                alas.pass(at(8, 0))
                XCTAssertEqual(alas.rang, [at(5, 5), backup], "\(kind), handed off at 5:\(off)")
            }
        }
    }

    /// It rang at 3:30, and by the corrected time she is due at 3:36: that is still
    /// ahead when Ala hands off, but this phone won't ring for it a second time.
    func testHandingOffJustBeforeTheCorrectedTimeLeavesABackup() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            for scheduled in [true, false] {
                try startTheNight(kind, scheduled: scheduled)
                let id = try await alas.bottle(at(0, 30), at: at(0, 40))
                try await alas.takeOver(at(1, 0))
                try await alas.stop(at(3, 31))
                try await alas.correct(id, to: at(0, 36), at: at(3, 32))
                try await alas.handOff(at(3, 33))
                XCTAssertEqual(minutes(alas, until: at(6, 0)), rings((3, 30), (4, 6)), "\(kind), \(scheduled)")
            }
        }
    }

    func testHandingOffASnoozedAlarmTakesTheSnoozeAway() async throws {
        try startTheNight(scheduled: false)
        try await alas.bottle(at(0, 30), at: at(0, 40))
        try await alas.takeOver(at(1, 0))
        try await alas.handOff(at(3, 33))
        XCTAssertEqual(Array(alas.alarms.values), [at(4, 0)])
    }

    func testHandingOffBeforeSheIsDueRingsBothOnce() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            try startTheNight(kind, scheduled: false)
            try await alas.bottle(at(0, 30), at: at(0, 40))
            try await alas.takeOver(at(1, 0))
            try await kileys.hears(from: alas, at: at(1, 1))
            try await alas.handOff(at(2, 0))
            try await kileys.hears(from: alas, at: at(2, 1))
            for phone in [alas!, kileys!] {
                try await phone.stop(at(3, 31))
                for now in [at(3, 32), at(4, 5)] { try await phone.refresh(now) }
                XCTAssertEqual(minutes(phone, until: at(5, 30)), rings((3, 30)), "\(kind), \(phone.name)")
            }
        }
    }

    /// Ala's new phone, with the log and "I'm on" from the old one.
    func testAnOldPhoneOfTheSameParentIsNobodyToBackUp() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            try startTheNight(kind, scheduled: false)
            for entry in try alas.context.fetch(LogEntry.request()) { (entry.deviceID, entry.loggedBy) = ("alas-old-phone", "Ala") }
            try await alas.bottle(at(0, 30), at: at(0, 40))
            try await alas.takeOver(at(1, 0))
            try await alas.stop(at(3, 31))
            try await alas.handOff(at(3, 32))
            XCTAssertEqual(minutes(alas, until: at(5, 30)), rings((3, 30)))
        }
    }

    // MARK: Twice for one feed

    func testABackupThatWokeKileyIsHersToAnswer() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            try startTheNight(kind, scheduled: false)
            try await alas.takeOver(at(0, 0))
            try await kileys.hears(from: alas, at: at(0, 1))
            try await kileys.bottle(at(0, 30), at: at(0, 40))
            try await kileys.stop(at(4, 1))
            try await kileys.refresh(at(4, 2))
            try await alas.handOff(at(4, 5))
            try await kileys.hears(from: alas, at: at(4, 6))
            XCTAssertEqual(minutes(kileys, until: at(5, 30)), rings((4, 0)), "\(kind): not again at 4:08")
        }
    }

    /// Ala corrects the time of a feed that has already rung on Kiley's phone.
    func testACorrectedTimeDoesNotRingAgainForAFeedAlreadyDue() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            for (corrected, again) in [(at(0, 25), []), (at(0, 35), []), (at(0, 5), []), (at(1, 30), [(4, 30)])] as [(Date, [(Int, Int)])] {
                try startTheNight(kind, scheduled: false)
                let feed = try await alas.bottle(at(0, 30), at: at(0, 40))
                try await kileys.hears(from: alas, at: at(0, 41))
                try await kileys.stop(at(3, 31))
                try await alas.correct(feed, to: corrected, at: at(3, 39))
                for now in [at(3, 40), at(3, 41)] { try await kileys.hears(from: alas, at: now) }
                XCTAssertEqual(minutes(kileys, until: at(5, 30)), rings((3, 30)) + again.map { Format.time(at($0.0, $0.1)) }, "\(kind): fed at \(Format.time(corrected))")
            }
        }
    }

    /// A few minutes either way can make it a feed of the other's shift. Nobody
    /// handed anything over, and the parent it woke is still the one it woke.
    func testATimeCorrectedAcrossTheHandoverDoesNotRingAgain() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            // Fed at 10:55 PM it comes due in Ala's shift, and at 11:03 in Kiley's.
            for (logged, corrected, isKileysShift) in [((22, 55), (23, 3), true), ((22, 55), (23, 3), false), ((23, 3), (22, 55), true)] {
                (alas, kileys) = (try Phone("Ala"), try Phone("Kiley"))
                try Phone.startTheNight(alas, kileys, kinds: [kind, kind], scheduled: true, evening: yesterday(19, 55))
                if !isKileysShift { try onlyAlasShift() }
                let first = yesterday(logged.0, logged.1), second = yesterday(corrected.0, corrected.1)
                let (woken, other): (Phone, Phone) = first < second ? (alas, kileys) : (kileys, alas)
                let id = try await alas.bottle(first, at: yesterday(23, 5))
                try await kileys.hears(from: alas, at: yesterday(23, 6))
                try await woken.stop(first.addingTimeInterval(3 * 3600 + 60))
                for (minute, fed) in [(10, second), (20, first), (30, second)] {
                    try await other.correct(id, to: fed, at: at(2, minute))
                    try await woken.hears(from: other, at: at(2, minute + 1))
                }
                woken.pass(at(4, 0))
                XCTAssertEqual(woken.rang.map(Format.time), [Format.time(first.addingTimeInterval(3 * 3600))], "\(kind), \(woken.name)'s, \(isKileysShift ? "Kiley" : "nobody") on after 2")
            }
        }
    }

    /// Fed earlier than was logged, or later but still due by the time it rang:
    /// the parent it woke has seen to that already.
    func testAStoppedAlarmRingsAgainOnlyIfSheWasNotDueYet() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            for scheduled in [true, false] {
                try startTheNight(kind, scheduled: scheduled)
                var id = try await alas.bottle(at(0, 30), at: at(0, 40))
                try await kileys.hears(from: alas, at: at(0, 41))
                try await kileys.stop(at(3, 31))
                try await alas.correct(id, to: at(0, 5), at: at(3, 50))
                try await kileys.hears(from: alas, at: at(3, 51))
                try await alas.bottle(at(0, 33), at: at(4, 0))
                try await kileys.hears(from: alas, at: at(4, 1))
                XCTAssertEqual(minutes(kileys, until: at(6, 0)), rings((3, 30)), "\(kind), \(scheduled): fed earlier")

                // The backup comes at 4:35, when she has been due since 4:26.
                try startTheNight(kind, scheduled: scheduled)
                try await alas.takeOver(at(3, 23))
                id = try await alas.bottle(at(0, 30), at: at(3, 35))
                try await alas.handOff(at(4, 5))
                try await alas.stop(at(4, 36))
                try await alas.correct(id, to: at(1, 26), at: at(4, 49))
                XCTAssertEqual(minutes(alas, until: at(6, 0)), rings((4, 35)), "\(kind), \(scheduled): fed later")

                // Kiley fed her as well, and iCloud only says so now. A feed that
                // comes due after that rings.
                try await kileys.bottle(at(1, 30), at: at(1, 40))
                try await alas.hears(from: kileys, at: at(5, 0))
                XCTAssertEqual(minutes(alas, until: at(6, 0)), rings((4, 35)), "\(kind), \(scheduled): fed by Kiley")
                try await alas.bottle(at(5, 10), at: at(5, 20))
                XCTAssertEqual(minutes(alas, until: at(9, 0)).count, 2, "\(kind), \(scheduled): fed again")
            }
        }
    }

    func testATimeCorrectedAcrossTheHandoverLeavesTheSnooze() async throws {
        let id = try await alas.bottle(yesterday(22, 55), at: yesterday(23, 0))
        try await kileys.hears(from: alas, at: yesterday(23, 1))
        alas.pass(at(1, 55))
        alas.snooze(at(1, 56))
        try await kileys.correct(id, to: yesterday(23, 3), at: at(1, 58))
        try await alas.hears(from: kileys, at: at(1, 59))
        alas.pass(at(4, 0))
        XCTAssertEqual(alas.rang, [at(1, 55)])
        XCTAssertEqual(alas.rangAfterSnooze, [at(2, 6)])
    }

    /// Corrected before it rang, to a time that has already gone by.
    func testACorrectedTimeThatHasPassedRingsSoon() async throws {
        try startTheNight(scheduled: false)
        let feed = try await alas.bottle(at(0, 30), at: at(0, 40))
        try await kileys.hears(from: alas, at: at(0, 41))
        try await alas.correct(feed, to: at(0, 0), at: at(3, 5))
        try await kileys.hears(from: alas, at: at(3, 6))
        XCTAssertEqual(minutes(kileys, until: at(5, 30)), rings((3, 8)))
    }

    func testAFeedBothParentsLoggedRingsOnce() async throws {
        for kind in [Phone.Kind.alarm, .reminder] {
            try startTheNight(kind, scheduled: false)
            try await alas.bottle(at(0, 30), at: at(0, 40))
            try await kileys.bottle(at(0, 33), at: at(0, 45))
            try await alas.stop(at(3, 31))
            try await alas.hears(from: kileys, at: at(3, 35))
            XCTAssertEqual(minutes(alas, until: at(5, 30)), rings((3, 30)))
        }
    }

    func testCorrectingTheTimeAfterHandingOffKeepsTheBackup() async throws {
        for scheduled in [true, false] {
            try startTheNight(scheduled: scheduled)
            let feed = try await alas.bottle(at(0, 30), at: at(0, 40))
            try await alas.takeOver(at(1, 0))
            try await alas.stop(at(3, 31))
            try await alas.handOff(at(3, 32))
            try await alas.correct(feed, to: at(0, 5), at: at(3, 39))
            XCTAssertEqual(minutes(alas, until: at(5, 30)), rings((3, 30), (4, 0)))
        }
    }
}
