import XCTest
@testable import Mina

/// A clinician checks whose page it is by the date of birth.
final class ReportBirthdayTests: XCTestCase {
    private func calendar(_ zone: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
        return calendar
    }

    private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, in calendar: Calendar) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
    }

    private func period(born birthDate: Date?, now: Date, in calendar: Calendar) -> String {
        let stats = TrendMath.stats(entries: [], days: 8, now: now, calendar: calendar)
        return ReportContent(babyName: "Mina", birthDate: birthDate, age: ChildAge.description(birthDate: birthDate, on: now, calendar: calendar), stats: stats,
                             entries: [], growth: [], milestones: [], unit: .ounces, calendar: calendar).period
    }

    /// The day as this phone writes it, whatever its region.
    private func written(_ year: Int, _ month: Int, _ day: Int) throws -> String {
        try at(year, month, day, 12, in: .current).formatted(date: .abbreviated, time: .omitted)
    }

    func testTheLineUnderTheTitleSaysWhenSheWasBorn() throws {
        let here = Calendar.current
        let born = ChildAge.birthday(picked: try at(2026, 11, 23, in: here), now: try at(2026, 12, 24, in: here), calendar: here)
        XCTAssertEqual(period(born: born, now: try at(2026, 12, 24, 9, in: here), in: here),
                       "Born \(try written(2026, 11, 23)) · Log for \(try written(2026, 12, 17)) to \(try written(2026, 12, 24))")
    }

    /// The same day the age beside it is counted from, on either side of the
    /// world: also a midnight that 1.1.1 saved, just before the day turns.
    func testItIsTheDayTheAgeIsCountedFrom() throws {
        for zone in ["Pacific/Honolulu", "America/Los_Angeles", "Europe/London", "Asia/Tokyo", "Pacific/Auckland"] {
            let there = try calendar(zone)
            let now = try at(2026, 12, 24, 9, in: there)
            for hour in [0, 12, 23] {
                XCTAssertTrue(period(born: try at(2026, 11, 23, hour, in: there), now: now, in: there).hasPrefix("Born \(try written(2026, 11, 23)) · "), "\(zone), \(hour):00")
            }
        }
    }

    func testBornTodayIsBorn() throws {
        let now = try at(2026, 12, 24, 9, in: .current)
        XCTAssertTrue(period(born: now, now: now, in: .current).hasPrefix("Born \(try written(2026, 12, 24)) · Log for "))
    }

    /// Without a birthday there is nothing to say, and a baby who is "Arriving soon" isn't born.
    func testNoBirthdayYet() throws {
        let now = try at(2026, 12, 24, 9, in: .current)
        for birthDate in [nil, try at(2026, 12, 25, in: .current)] {
            XCTAssertEqual(period(born: birthDate, now: now, in: .current), "Log for \(try written(2026, 12, 17)) to \(try written(2026, 12, 24))")
        }
    }
}
