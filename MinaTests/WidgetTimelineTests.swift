import XCTest
@testable import Mina

final class WidgetTimelineTests: XCTestCase {
    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func date(_ calendar: Calendar, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    func testTheDayRollsOverAtMidnightNotAtTheNextHalfHour() {
        let calendar = calendar("America/New_York")
        let now = date(calendar, 6, 10, 22, 10)
        let dates = WidgetTimeline.dates(from: now, calendar: calendar)
        XCTAssertEqual(dates.first, now)
        XCTAssertTrue(dates.contains(date(calendar, 6, 11, 0, 0)))
        XCTAssertEqual(dates, dates.sorted())
        XCTAssertEqual(dates.count, 10, "nine half hours and midnight")
    }

    func testNoExtraEntryWhenMidnightIsFarOffOrAlreadyThere() {
        let calendar = calendar("America/New_York")
        XCTAssertEqual(WidgetTimeline.dates(from: date(calendar, 6, 10, 9, 0), calendar: calendar).count, 9)
        let onTheHour = WidgetTimeline.dates(from: date(calendar, 6, 10, 23, 0), calendar: calendar)
        XCTAssertEqual(onTheHour.count, 9)
        XCTAssertEqual(Set(onTheHour).count, 9)
    }

    func testADayThatStartsAtOneInTheMorning() {
        // Clocks go from 00:00 to 01:00 in Beirut on 29 March 2026.
        let calendar = calendar("Asia/Beirut")
        let dates = WidgetTimeline.dates(from: date(calendar, 3, 28, 22, 10), calendar: calendar)
        XCTAssertTrue(dates.contains(calendar.startOfDay(for: date(calendar, 3, 29, 12, 0))))
        let next = WidgetTimeline.dates(from: date(calendar, 3, 29, 22, 10), calendar: calendar)
        XCTAssertTrue(next.contains(date(calendar, 3, 30, 0, 0)))
        XCTAssertFalse(next.contains(date(calendar, 3, 30, 1, 0)))
    }
}
