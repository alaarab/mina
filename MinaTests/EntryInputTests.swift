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
        let typed = EntryInput.typed("", replacing: "4")
        XCTAssertEqual(typed.text, "")
        XCTAssertEqual(typed.value, 0)
        XCTAssertEqual(EntryInput.text(0), "")
    }

    func testTypingKeepsWhatWasTypedAlsoPastTheLimit() {
        func check(_ text: String, _ old: String, _ expected: String, _ value: Double, line: UInt = #line) {
            let typed = EntryInput.typed(text, replacing: old)
            XCTAssertEqual(typed.text, expected, line: line)
            XCTAssertEqual(typed.value, value, line: line)
        }
        check("4.", "4", "4.", 4)
        check("4,5", "4,", "4,5", 4.5)
        check("4.5.", "4.5", "4.5", 4.5)
        check("45", "4", "45", 45)
        check("200", "20", "200", 200)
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

        let saved = Measure.celsius(fromDisplay: EntryInput.tenths(fahrenheit), unit: .imperial)
        XCTAssertEqual(EntryInput.reading(celsius: saved, imperial: true), 100.4, "opens in the editor as it was read")
        XCTAssertEqual(EntryInput.reading(celsius: 0, imperial: true), 0)

        XCTAssertTrue(EntryInput.isFever(38, imperial: false))
        XCTAssertFalse(EntryInput.isFever(37.9, imperial: false))
        var celsius = 39.0
        for _ in 1...10 { celsius -= 0.1 }
        XCTAssertTrue(EntryInput.isFever(celsius, imperial: false))
    }

    // MARK: Growth

    func testCorrectingOneMeasurementLeavesTheOthersExact() {
        var growth = GrowthInput(grams: 3290, lengthCM: 50.2, headCM: 34.1, unit: .imperial)
        XCTAssertEqual(growth.fields.pounds, 7)
        XCTAssertEqual(growth.fields.ounces, 4.1)
        XCTAssertEqual(growth.fields.length, 19.75)
        XCTAssertEqual(growth.grams, 3290, "shown rounded, kept exact")

        growth.fields.length = 20
        XCTAssertEqual(growth.lengthCM, 50.8, accuracy: 0.001)
        XCTAssertEqual(growth.grams, 3290)
        XCTAssertEqual(growth.headCM, 34.1)

        growth.fields.pounds = 8
        growth.fields.ounces = 0
        XCTAssertEqual(growth.grams, 128 * Measure.gramsPerOunce, accuracy: 0.001)
    }

    func testPoundsRollOverInsteadOfShowingSixteenOunces() {
        let growth = GrowthInput(grams: 3628, unit: .imperial)
        XCTAssertEqual(growth.fields.pounds, 8)
        XCTAssertEqual(growth.fields.ounces, 0)
    }

    func testMetricGrowthAndEmptiness() {
        var growth = GrowthInput(unit: .metric)
        XCTAssertTrue(growth.isEmpty)
        growth.fields.kilograms = 3.55
        XCTAssertEqual(growth.grams, 3550, accuracy: 0.001)
        XCTAssertFalse(growth.isEmpty)
        growth.fields.kilograms = 0
        growth.fields.head = 34
        XCTAssertFalse(growth.isEmpty)
        XCTAssertEqual(growth.headCM, 34)
    }

    // MARK: Times

    func testALongerSessionKeepsTheStartItMovedToYesterday() {
        let midnight = Calendar.current.startOfDay(for: now)
        let opened = midnight.addingTimeInterval(6 * 60)
        var session = EntryInput.FinishedSession(minutes: 5)
        session.chosen = midnight
        XCTAssertEqual(session.start(opened: opened, now: opened), midnight)
        session.setMinutes(10, now: opened)
        let shown = session.start(opened: opened, now: opened)
        XCTAssertEqual(shown, midnight.addingTimeInterval(-4 * 60))
        let saved = session.start(opened: opened, now: midnight.addingTimeInterval(12 * 60))
        XCTAssertEqual(saved, shown)
        XCTAssertEqual(saved.addingTimeInterval(session.length), opened)
    }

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
