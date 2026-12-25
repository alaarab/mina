import XCTest
@testable import Mina

/// Lines on Today that broke in the wrong place, or before their end.
final class LinesOnTodayTests: XCTestCase {
    /// "4 oz today · 4", and "oz stashed" under it.
    func testWhatWasPumpedAndWhatIsStashedHaveALineEach() {
        XCTAssertEqual(TodayLog.pumped(120, stash: 240, unit: .milliliters), "120 ml today\n240 ml stashed")
        XCTAssertEqual(TodayLog.pumped(120, stash: 0, unit: .milliliters), "120 ml today\n0 ml stashed", "it went straight into a bottle")
        XCTAssertEqual(TodayLog.pumped(0, stash: 240, unit: .milliliters), "240 ml stashed")
        XCTAssertNil(TodayLog.pumped(0, stash: 0, unit: .milliliters))
    }

    func testVoiceOverPausesBetweenThem() {
        XCTAssertEqual(Spoken.button("Pump", "4 oz today\n4 oz stashed"), "Pump, 4 ounces today, 4 ounces stashed")
        XCTAssertEqual(Spoken.button("Bottle", "Last 4 oz"), "Bottle, Last 4 ounces")
        XCTAssertEqual(Spoken.button("Note", nil), "Note")
    }

    /// "★ By 2 months: reacts to loud soun…"
    func testAMilestoneIsNeverCutOff() {
        for isLarge in [false, true] {
            let lines = TodayLog.rowLines(.milestone, isLarge: isLarge)
            XCTAssertNil(lines.title)
            XCTAssertNil(lines.under, "what they wrote about it")
        }
        for kind in EntryKind.allCases where kind != .milestone {
            XCTAssertEqual(TodayLog.rowLines(kind, isLarge: false).title, 2, "a long note opens with a tap")
            XCTAssertEqual(TodayLog.rowLines(kind, isLarge: false).under, 1)
            XCTAssertEqual(TodayLog.rowLines(kind, isLarge: true).title, 3)
            XCTAssertEqual(TodayLog.rowLines(kind, isLarge: true).under, 2)
        }
    }
}
