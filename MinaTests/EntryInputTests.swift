import Foundation
import XCTest
#if MINA_ENTRY_INPUT
@testable import MinaEntryInput
#else
@testable import Mina
#endif

final class EntryInputTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Numbers

    func testReadsTheDecimalPadOfAnyRegion() {
        XCTAssertEqual(EntryInput.number("4.5"), 4.5)
        XCTAssertEqual(EntryInput.number("4,5"), 4.5)
        XCTAssertEqual(EntryInput.number("٤٫٥"), 4.5)
        XCTAssertEqual(EntryInput.number("१२०"), 120)
        XCTAssertEqual(EntryInput.number(" 120 "), 120)
        XCTAssertEqual(EntryInput.number(".5"), 0.5)
        XCTAssertEqual(EntryInput.number("4."), 4)
        XCTAssertEqual(EntryInput.number("."), 0)
        for text in ["", "4..5", "1,000.5", "-4", "4 oz"] { XCTAssertNil(EntryInput.number(text), text) }
    }

    func testClearingTheFieldIsZeroNotTheOldAmount() {
        let typed = EntryInput.typed("", replacing: "4", maximum: 20)
        XCTAssertEqual(typed.text, "")
        XCTAssertEqual(typed.value, 0)
        XCTAssertEqual(EntryInput.text(0), "")
    }

    func testTypingKeepsWhatWasTypedAndStopsAtTheMaximum() {
        func check(_ text: String, _ old: String, _ expected: String, _ value: Double, line: UInt = #line) {
            let typed = EntryInput.typed(text, replacing: old, maximum: 20)
            XCTAssertEqual(typed.text, expected, line: line)
            XCTAssertEqual(typed.value, value, line: line)
        }
        check("4.", "4", "4.", 4)
        check("4,5", "4,", "4,5", 4.5)
        check("4.5.", "4.5", "4.5", 4.5)
        check("45", "4", "20", 20)
        check("200", "20", "20", 20)
        check("4x", "junk", "", 0)
    }

    // MARK: Temperature

    func testFeverWarningStartsAtTheReadingOnScreen() {
        var fahrenheit = 98.6
        for _ in 1...17 { fahrenheit += 0.1 }
        XCTAssertFalse(EntryInput.isFever(fahrenheit, imperial: true), "100.3")
        fahrenheit += 0.1
        XCTAssertEqual(String(format: "%.1f", fahrenheit), "100.4")
        XCTAssertLessThan(fahrenheit, 100.4, "the drift this guards against")
        XCTAssertTrue(EntryInput.isFever(fahrenheit, imperial: true))
        XCTAssertEqual(EntryInput.tenths(fahrenheit), 100.4)

        XCTAssertTrue(EntryInput.isFever(38, imperial: false))
        XCTAssertFalse(EntryInput.isFever(37.9, imperial: false))
        var celsius = 39.0
        for _ in 1...10 { celsius -= 0.1 }
        XCTAssertTrue(EntryInput.isFever(celsius, imperial: false))
    }

    // MARK: Times

    func testAFinishedSessionCountsBackFromNow() {
        XCTAssertEqual(EntryInput.finishedStart(nil, length: 15 * 60, now: now), now.addingTimeInterval(-15 * 60))
    }

    func testAFinishedSessionCannotEndInTheFuture() {
        let fiveMinutesAgo = now.addingTimeInterval(-5 * 60)
        XCTAssertEqual(EntryInput.finishedStart(fiveMinutesAgo, length: 15 * 60, now: now), now.addingTimeInterval(-15 * 60))
        XCTAssertEqual(EntryInput.finishedStart(now.addingTimeInterval(600), length: 0, now: now), now)
    }

    func testAnEarlierStartIsLeftAlone() {
        let anHourAgo = now.addingTimeInterval(-3600)
        XCTAssertEqual(EntryInput.finishedStart(anHourAgo, length: 15 * 60, now: now), anHourAgo)
    }

    func testSideLogFollowsACorrectedStartAndSide() {
        let start = Date(timeIntervalSince1970: 700)
        XCTAssertEqual(EntryInput.sideLog("left:1000", start: start, side: nil), "left:700")
        XCTAssertEqual(EntryInput.sideLog("left:1000", start: start, side: "right"), "right:700")
        XCTAssertEqual(EntryInput.sideLog("left:1000|right:1600", start: start, side: nil), "left:700|right:1600")
        XCTAssertEqual(EntryInput.sideLog("", start: start, side: "right"), "", "a timer with no side log keeps none")
    }
}
