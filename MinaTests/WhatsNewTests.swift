import XCTest
@testable import Mina

/// When a phone that was updated opens on What's new.
final class WhatsNewTests: XCTestCase {
    func testWhatsNewWaitsForTheMorning() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        func isDue(_ hour: Int, seen: String? = "1.1.1") throws -> Bool {
            let date = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: hour)))
            return Changelog.isDue(seen: seen, current: "1.2.0", at: date, calendar: calendar)
        }
        XCTAssertFalse(try isDue(3), "updated overnight, opened for a feed")
        XCTAssertFalse(try isDue(23))
        XCTAssertTrue(try isDue(9))
        XCTAssertTrue(try isDue(9, seen: nil), "from a version that didn't keep track")
        XCTAssertFalse(try isDue(9, seen: "1.2.0"))
    }
}
