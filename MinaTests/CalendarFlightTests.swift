import XCTest
@testable import Mina

final class CalendarFlightTests: XCTestCase {
    /// The month section, with the editor open over it, starts again when what
    /// it is known by changes. A note typed on the plane was gone after landing.
    func testTheMonthOnScreenIsTheSameOneAfterAFlight() throws {
        func calendar(_ zone: String) throws -> Calendar {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
            return calendar
        }
        let newYork = try calendar("America/New_York"), losAngeles = try calendar("America/Los_Angeles")
        let day = try XCTUnwrap(newYork.date(from: DateComponents(year: 2026, month: 12, day: 24)))
        let shown = MonthGrid.Day(day, calendar: newYork)
        let landed = MonthGrid.Day(shown.start(in: losAngeles), calendar: losAngeles)
        XCTAssertNotEqual(newYork.dateInterval(of: .month, for: day)?.start, losAngeles.dateInterval(of: .month, for: landed.start(in: losAngeles))?.start)
        XCTAssertEqual(landed.month, shown.month)
        let january = try XCTUnwrap(newYork.date(byAdding: .month, value: 1, to: day))
        XCTAssertNotEqual(MonthGrid.Day(january, calendar: newYork).month, shown.month)
        let yearBefore = try XCTUnwrap(newYork.date(byAdding: .year, value: -1, to: day))
        XCTAssertNotEqual(MonthGrid.Day(yearBefore, calendar: newYork).month, shown.month)
    }
}
