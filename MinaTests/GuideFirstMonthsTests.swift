import Foundation
import XCTest
@testable import Mina

/// Where the Guide said something else than the AAP's page about the same thing.
/// The quotes and the pages are next to the lines, in `Guidance.stages`.
final class GuideFirstMonthsTests: XCTestCase {
    private func text(_ lines: KeyPath<GuideStage, [String]>, day: Int) -> String { Guidance.stage(forAgeDays: day)[keyPath: lines].joined(separator: "\n") }

    /// Up to 3 oz was in the Guide, and half of it in the first bottle Mina suggests.
    func testABottleInTheFirstWeekIsTwoOuncesAtMost() {
        for day in 0...6 {
            XCTAssertEqual(Guidance.stage(forAgeDays: day).expectation.mlPerFeed?.upperBound, 60, "day \(day)")
            XCTAssertFalse(text(\.feeding, day: day).contains("3 oz"), "day \(day)")
        }
    }

    /// It came up in month 2, for breastfed babies, "if the doctor recommends them".
    func testVitaminDStartsInTheFirstDays() {
        for day in [3, 6, 28, 55] {
            XCTAssertTrue(text(\.feeding, day: day).contains("Vitamin D: 400 IU a day"), "day \(day)")
            XCTAssertTrue(text(\.feeding, day: day).contains("27 oz (800 ml) of formula"), "day \(day)")
        }
    }

    /// 4 to 5 oz a week is a pound and a quarter a month.
    func testGrowthInTheFirstThreeMonths() {
        XCTAssertTrue(text(\.growth, day: 20).contains("1.5–2 inches (4–5 cm)"))
        for day in [28, 55, 56, 90] { XCTAssertTrue(text(\.growth, day: day).contains("1.5–2 lb"), "day \(day)") }
    }

    func testWakingAtNightIsNotAShortcoming() {
        XCTAssertFalse(text(\.sleep, day: 20).contains("bonus"))
        XCTAssertTrue(text(\.sleep, day: 20).contains("Waking often is healthy"))
    }
}
