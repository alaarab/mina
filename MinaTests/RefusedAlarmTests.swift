import UserNotifications
import XCTest
@testable import Mina

/// iOS can turn an alarm down. Mina wrote that to the system log and went on, so
/// a parent who fed her from the Lock Screen slept on an alarm there wasn't.
@MainActor
final class RefusedAlarmTests: XCTestCase {
    private var before: [String: Any] = [:]
    override func setUp() async throws { before = SimulatedPhone.settings() }
    override func tearDown() async throws { SimulatedPhone.restore(before) }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    private func says(_ phone: SimulatedPhone, at now: Date) async throws -> NextAlarm? {
        try await phone.use {
            let baby = try XCTUnwrap(FeedAlerts.outlook(logbook: phone.logbook, in: phone.context, for: phone.baby, now: now))
            return NextAlarm.find(for: baby, held: Array(phone.alarms.keys), pending: [], isSupported: true, now: now)
        }
    }

    func testItIsTriedAgainAtOnce() async throws {
        let sams = try SimulatedPhone("Sam")
        sams.refusals = 1
        try await sams.bottle(at(0), at: at(0, 5))
        XCTAssertEqual(Array(sams.alarms.values), [at(3)])
    }

    func testTheParentIsToldOnceAndUntilThereIsOne() async throws {
        let sams = try SimulatedPhone("Sam")
        sams.refusals = 2
        try await sams.bottle(at(0), at: at(0, 5))
        XCTAssertEqual(sams.alarms.count, 0)
        let missing = try await says(sams, at: at(0, 5))
        XCTAssertEqual(MissingAlarm.step(for: missing, told: nil), .tell(at(3)))
        XCTAssertEqual(MissingAlarm.step(for: missing, told: at(3)), .leave, "a wet diaper later")
        XCTAssertEqual(MissingAlarm.step(for: missing, told: at(2)), .tell(at(3)), "that was another feed")

        let due = try await says(sams, at: at(3, 1))
        XCTAssertEqual(MissingAlarm.step(for: due, told: at(3)), .leave, "it still says why nothing rang")

        try await sams.refresh(at(0, 20))
        XCTAssertEqual(Array(sams.alarms.values), [at(3)])
        let set = try await says(sams, at: at(0, 20))
        XCTAssertEqual(MissingAlarm.step(for: set, told: at(3)), .takeBack)
        XCTAssertEqual(MissingAlarm.step(for: set, told: nil), .leave)
    }

    func testUndoingTheOnlyFeedWithdrawsTheWarning() async throws {
        let sams = try SimulatedPhone("Sam")
        sams.refusals = 2
        try await sams.bottle(at(0), at: at(0, 5))
        let entry = try XCTUnwrap(sams.logbook.lastFeed(for: sams.baby, now: at(0, 6), in: sams.context))
        try sams.logbook.delete(entry, in: sams.context)
        let baby = try XCTUnwrap(FeedAlerts.outlook(logbook: sams.logbook, in: sams.context, now: at(0, 6)))
        let next = NextAlarm.find(for: baby, held: [], pending: [], now: at(0, 6))
        XCTAssertNil(next)
        XCTAssertEqual(MissingAlarm.step(for: next, told: at(3), hasFeed: baby.alarm.feed != nil), .takeBack)
        XCTAssertEqual(MissingAlarm.step(for: nil, told: at(3)), .leave)
    }

    func testNobodyIsToldOfAnAlarmTheyDoNotWant() {
        for why in [NextAlarm.Why.off, .blocked, .noGuess, .partners("Kim", at: at(3)), .quiet(at(3))] {
            XCTAssertEqual(MissingAlarm.step(for: NextAlarm.none(why, isAlarm: true), told: nil), .leave)
        }
        XCTAssertEqual(MissingAlarm.step(for: NextAlarm.none(.missing(at(3)), isAlarm: false), told: nil), .leave, "a reminder is a notification itself")
        XCTAssertEqual(MissingAlarm.step(for: nil, told: at(3)), .leave, "iOS can't say")
    }

    func testWhatItSaysAndWhen() async throws {
        var baby = FeedAlerts.Outlook()
        (baby.babyID, baby.babyName) = ("mina", "Mina")
        let soon = MissingAlarm.request(for: baby, due: at(3), now: at(0, 5), quietUntil: nil)
        XCTAssertEqual(soon.content.title, "No alarm for Mina's next feed")
        XCTAssertEqual(soon.content.body, "iOS didn't set it. Open Mina to try again, or set an alarm in the Clock app for \(Format.time(at(3))).")
        XCTAssertEqual((soon.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval, 60)
        let quiet = MissingAlarm.request(for: baby, due: at(3), now: at(0, 5), quietUntil: at(2))
        XCTAssertEqual((quiet.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval, 115 * 60, "a quiet phone stays quiet")
    }
}
