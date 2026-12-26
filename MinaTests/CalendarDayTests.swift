import XCTest
@testable import Mina

/// The month grid's days and the words over a day.
final class CalendarDayTests: XCTestCase {
    private func calendar(_ zone: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
        return calendar
    }

    /// Paraguay's clocks went forward at midnight on Sunday 1 October 2023, so
    /// that month starts at 1 AM. The days after it don't.
    func testEveryCellIsTheStartOfItsDay() throws {
        for (zone, year, month) in [("America/Asuncion", 2023, 10), ("America/Santiago", 2026, 9), ("America/Los_Angeles", 2026, 3), ("America/Los_Angeles", 2026, 11)] {
            let calendar = try calendar(zone)
            let middle = try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: 15, hour: 12)))
            let days = MonthGrid.cells(for: middle, calendar: calendar).compactMap { $0 }
            XCTAssertEqual(days.map { calendar.component(.day, from: $0) }, Array(1...days.count), zone)
            // The entries of a day are looked up by this date.
            for day in days { XCTAssertEqual(day, calendar.startOfDay(for: day), "\(zone) \(day)") }
        }
    }

    /// Picked in New York, then opened in Los Angeles without quitting. New
    /// York's midnight is still the evening before there.
    func testTheDayOnScreenSurvivesAFlight() throws {
        let newYork = try calendar("America/New_York"), losAngeles = try calendar("America/Los_Angeles"), tokyo = try calendar("Asia/Tokyo")
        let first = try XCTUnwrap(newYork.date(from: DateComponents(year: 2026, month: 12, day: 1)))
        let shown = MonthGrid.Day(first, calendar: newYork)
        XCTAssertEqual(shown.start(in: newYork), first)
        for calendar in [losAngeles, tokyo] {
            let day = shown.start(in: calendar)
            XCTAssertEqual(calendar.dateComponents([.year, .month, .day], from: day), DateComponents(year: 2026, month: 12, day: 1))
            XCTAssertTrue(MonthGrid.cells(for: day, calendar: calendar).contains(day), "one of the cells is the selected one")
        }
    }

    func testADayStartingAtOneIsStillItsDay() throws {
        let santiago = try calendar("America/Santiago")
        let noon = try XCTUnwrap(santiago.date(from: DateComponents(year: 2026, month: 9, day: 6, hour: 12)))
        XCTAssertEqual(MonthGrid.Day(noon, calendar: santiago).start(in: santiago), santiago.startOfDay(for: noon))
    }

    func testTheYearIsSaidOnlyWhenItIsAnother() throws {
        let calendar = Calendar.current
        func day(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 9)))
        }
        let newYears = try day(2027, 1, 1)
        XCTAssertEqual(MonthGrid.title(of: newYears, now: newYears), "Today")
        XCTAssertEqual(MonthGrid.title(of: try day(2026, 12, 31), now: newYears), "Yesterday", "not “Yesterday 2026”")
        XCTAssertTrue(MonthGrid.title(of: try day(2026, 12, 30), now: newYears).hasSuffix(", 2026"))
        XCTAssertFalse(MonthGrid.title(of: try day(2026, 12, 3), now: try day(2026, 12, 24)).contains("2026"))
    }

    func testASleepWithTheSameStartAndWakeIsSpoken() {
        let now = Date.now, day = Calendar.current.startOfDay(for: now)
        let sleep = looseEntry(.sleep, at: now, until: now)
        let label = MonthGrid.spoken(day, byDay: [day: [sleep]], now: now)
        XCTAssertTrue(label.contains("1 entry"), label)
        XCTAssertFalse(label.contains("nothing logged"), label)
        XCTAssertTrue(MonthGrid.spoken(day, byDay: [:], now: now).contains("nothing logged"))
    }

    func testADayWithOnlyLastNightsSleepIsNotCalledEmpty() throws {
        let calendar = try calendar("America/Los_Angeles")
        func date(_ day: Int, _ hour: Int) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour)))
        }
        let night = looseEntry(.sleep, at: try date(9, 21))
        night.endedAt = try date(10, 5)
        let day = try date(10, 0), now = try date(20, 12)
        let summary = DaySummary(entries: [night], day: day, now: now, calendar: calendar)
        XCTAssertEqual(summary.sleepSeconds, 5 * 3600)
        XCTAssertEqual(MonthGrid.emptyDay(day, sleepSeconds: summary.sleepSeconds, now: now, calendar: calendar), "Only the sleep that began the evening before.")
        XCTAssertEqual(MonthGrid.emptyDay(try date(12, 0), sleepSeconds: 0, now: now, calendar: calendar), "Nothing was logged this day.")
        XCTAssertEqual(MonthGrid.emptyDay(try date(21, 0), sleepSeconds: 0, now: now, calendar: calendar), "That day hasn't come yet.")
    }
}
