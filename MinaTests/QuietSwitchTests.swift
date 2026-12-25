import XCTest
@testable import Mina

/// The quiet hours switch in Settings.
final class QuietSwitchTests: XCTestCase {
    private let keys = [Quiet.untilKey, Quiet.hoursOnKey, Quiet.hoursStartKey, Quiet.hoursEndKey, Quiet.hoursSkippedUntilKey]
    private func date(_ day: Int, _ hour: Int) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour))! }

    override func setUp() {
        tearDown()
        Quiet.hoursStart = 22 * 60
        Quiet.hoursEnd = 7 * 60
    }
    override func tearDown() { for key in keys { Prefs.defaults.removeObject(forKey: key) } }

    private func flip(_ on: Bool) {
        Quiet.hoursOn = on   // the switch writes it by itself
        Quiet.hoursSwitched(on: on)
    }

    /// Alerts back on at 11 PM for a feed, then Quiet hours off and on again at
    /// 1 AM to have them quiet after all. The switch was on, and the 3 AM alarm rang.
    func testTurnedOnInTheNightItIsQuietAtOnce() {
        flip(true)
        Quiet.resume(now: date(10, 23))
        XCTAssertFalse(Quiet.isQuiet(at: date(11, 3)))
        flip(false)
        XCTAssertFalse(Quiet.isQuiet(at: date(11, 3)))
        flip(true)
        XCTAssertTrue(Quiet.isQuiet(at: date(11, 3)))
        XCTAssertNotNil(Quiet.label(now: date(11, 3)), "and Settings says so under the switch")
    }

    func testTurnedOffAPauseStillCounts() {
        flip(true)
        Quiet.until = date(11, 2)
        flip(false)
        XCTAssertTrue(Quiet.isQuiet(at: date(11, 1)))
        XCTAssertFalse(Quiet.isQuiet(at: date(11, 3)))
    }
}
