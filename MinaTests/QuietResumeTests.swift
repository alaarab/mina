import XCTest
@testable import Mina

final class QuietResumeTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    override func setUp() {
        clear()
        Quiet.hoursOn = true
        Quiet.hoursStart = 22 * 60
        Quiet.hoursEnd = 7 * 60
    }
    override func tearDown() { clear() }

    private func clear() {
        for key in [Quiet.untilKey, Quiet.hoursOnKey, Quiet.hoursStartKey, Quiet.hoursEndKey, Quiet.hoursSkippedUntilKey] {
            Prefs.defaults.removeObject(forKey: key)
        }
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour, minute: minute))!
    }

    func testTurningAlertsBackOnLastsForThatNightOnly() {
        XCTAssertTrue(Quiet.isQuiet(at: date(10, 23), calendar: calendar))
        Quiet.resume(now: date(10, 23), calendar: calendar)
        XCTAssertFalse(Quiet.isQuiet(at: date(10, 23), calendar: calendar))
        XCTAssertFalse(Quiet.isQuiet(at: date(11, 3), calendar: calendar), "the 3 AM alarm rings")
        XCTAssertNil(Quiet.label(now: date(11, 3), calendar: calendar))
        XCTAssertTrue(Quiet.isQuiet(at: date(11, 22, 30), calendar: calendar), "the next night is quiet again")
    }

    func testAfterMidnightTheNightEndsThatMorning() {
        Quiet.resume(now: date(11, 2), calendar: calendar)
        XCTAssertEqual(Quiet.hoursSkippedUntil, date(11, 7))
        XCTAssertTrue(Quiet.isQuiet(at: date(11, 23), calendar: calendar))
    }

    func testEndingAPauseInTheDayLeavesTonightQuiet() {
        Quiet.until = date(10, 18)
        Quiet.resume(now: date(10, 15), calendar: calendar)
        XCTAssertFalse(Quiet.isQuiet(at: date(10, 15), calendar: calendar))
        XCTAssertNil(Quiet.hoursSkippedUntil)
        XCTAssertTrue(Quiet.isQuiet(at: date(10, 23), calendar: calendar))
    }

    func testAPauseStillWorksOnANightThatWasCutShort() {
        Quiet.resume(now: date(10, 23), calendar: calendar)
        Quiet.until = date(11, 1)
        XCTAssertTrue(Quiet.isQuiet(at: date(11, 0, 30), calendar: calendar))
        XCTAssertFalse(Quiet.isQuiet(at: date(11, 1, 30), calendar: calendar), "quiet for the time asked, then alerts again")
    }
}
