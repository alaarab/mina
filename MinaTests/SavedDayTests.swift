import XCTest
@testable import Mina

/// The day a shortcut holds on to is the one on the calendar, not the moment it
/// began: at midnight in New York it is still the evening before in California.
final class SavedDayTests: XCTestCase {
    private func calendar(_ zone: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
        return calendar
    }

    private func id(_ day: Int, month: Int, in calendar: Calendar) throws -> String {
        let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 15)))
        return DaySummaryEntity(day: date, summary: DaySummary(), unit: .ounces, babyName: "Ada", babyID: UUID(), calendar: calendar).id
    }

    func testItIsTheSameDayAfterAFlight() throws {
        let zones = ["America/New_York", "America/Los_Angeles", "Europe/London", "Asia/Tokyo", "Pacific/Auckland", "America/Santiago"]
        for from in zones {
            // The clocks change on some of these, in Santiago at midnight.
            for (month, day) in [(5, 1), (3, 8), (9, 6), (12, 31)] {
                let id = try id(day, month: month, in: calendar(from))
                for zone in zones {
                    let there = try calendar(zone), read = try XCTUnwrap(DaySummaryEntity.parts(of: id, calendar: there), id)
                    XCTAssertEqual(there.dateComponents([.month, .day], from: read.day), DateComponents(month: month, day: day), "\(from) to \(zone)")
                    XCTAssertNotNil(read.babyID)
                }
            }
        }
    }

    /// 1.1.1's ids are moments, and are read as such.
    func testAnOldIdIsStillRead() throws {
        let old = try XCTUnwrap(DaySummaryEntity.parts(of: "2026-05-01T04:00:00Z"))
        XCTAssertEqual(old.day, Date(timeIntervalSince1970: 1_777_608_000))
        XCTAssertNil(old.babyID)
        for wrong in ["", "today", "2026-05", "|"] { XCTAssertNil(DaySummaryEntity.parts(of: wrong), wrong) }
    }
}
