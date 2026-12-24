import XCTest
@testable import Mina

final class DayFindingTests: XCTestCase {
    /// Santiago's clocks go forward at midnight, so 6 September 2026 starts at 1 AM.
    func testEveryEntryLandsOnItsOwnDayInAnyOrder() throws {
        for zone in ["America/Santiago", "America/Los_Angeles", "Asia/Kathmandu"] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
            let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 4)))
            let oldestFirst = (0..<240).map { looseEntry(.bottle, at: start.addingTimeInterval(Double($0) * 1800)) }
            for entries in [oldestFirst, oldestFirst.reversed(), oldestFirst.shuffled()] {
                let byDay = DayGrouping.byDay(entries, calendar: calendar)
                XCTAssertEqual(byDay.values.reduce(0) { $0 + $1.count }, 240)
                for (day, logged) in byDay {
                    XCTAssertTrue(logged.allSatisfy { calendar.startOfDay(for: $0.startedAt!) == day }, "\(zone) \(day)")
                }
            }
            for run in DayGrouping.dayRuns(oldestFirst, calendar: calendar) {
                XCTAssertTrue(oldestFirst[run.range].allSatisfy { calendar.startOfDay(for: $0.startedAt!) == run.day }, "\(zone) \(run.day)")
            }
        }
    }
}
