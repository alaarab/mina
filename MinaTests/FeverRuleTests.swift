import XCTest
@testable import Mina

/// One rule for a fever, wherever Mina gives it.
final class FeverRuleTests: XCTestCase {
    private let calendar = Calendar.current
    private let now = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!

    private func born(days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: now)! }
    private func advice(_ reading: Double, days: Int?) -> String? { TemperatureAdvice.text(typed: reading, birthDate: days.map(born), on: now) }
    private func guide(days: Int) -> [String] { HelpRegion.unitedStates.whenToGetHelp(Guidance.stage(birthDate: born(days: days), on: now)) }

    // MARK: Her age

    /// Born on June 1st, she was in "Months 4–5" on August 31st, a day before she was three months old.
    func testMonthFourStartsTheDaySheIsThreeMonthsOld() throws {
        for (month, day) in [(6, 1), (12, 1), (2, 1), (11, 30), (8, 31), (1, 15)] {
            let birth = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: month, day: day)))
            let boundary = try XCTUnwrap(calendar.date(byAdding: .month, value: 3, to: birth)), before = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: boundary))
            XCTAssertEqual(Guidance.stage(birthDate: birth, on: before).id, "month-3", "\(month)/\(day)")
            XCTAssertEqual(Guidance.stage(birthDate: birth, on: boundary).id, "month-4", "\(month)/\(day)")
            XCTAssertTrue(TemperatureAdvice.isUnderThreeMonths(birth, on: before))
            XCTAssertFalse(TemperatureAdvice.isUnderThreeMonths(birth, on: boundary))
        }
    }
}
