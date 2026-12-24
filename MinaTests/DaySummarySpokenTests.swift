import XCTest
@testable import Mina

/// "How was yesterday?" to Siri, and the day's totals a shortcut reads out.
final class DaySummarySpokenTests: XCTestCase {
    private func spoken(_ change: (inout DaySummary) -> Void) -> String {
        var summary = DaySummary()
        change(&summary)
        return DaySummaryEntity(day: Date(timeIntervalSince1970: 1_780_000_000), summary: summary, unit: .ounces, babyName: "Mina").spoken
    }

    /// Nobody opened Mina that day. "0 feeds, 0 wet and 0 dirty diapers" is a baby who had nothing all day.
    func testADayNobodyLoggedIsNotADayWithoutAFeed() {
        XCTAssertEqual(spoken { _ in }, "Mina had no feeds, diapers or sleep logged.")
        XCTAssertTrue(spoken { $0.diapers = 1; $0.wet = 1 }.hasPrefix("Mina had 0 feeds, 1 wet and 0 dirty diaper."))
    }

    /// A toddler's day of meals was "0 feeds" and not a word about them.
    func testMealsCount() {
        XCTAssertEqual(spoken { $0.foods = 3; $0.diapers = 4; $0.wet = 4 }, "Mina had 3 food entries, 4 wet and 0 dirty diapers. No sleep was logged.")
        XCTAssertEqual(spoken { $0.foods = 1; $0.feeds = 2 }, "Mina had 2 feeds, 1 food entry, 0 wet and 0 dirty diapers. No sleep was logged.")
    }
}
