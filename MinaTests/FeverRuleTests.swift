import XCTest
@testable import Mina

/// One rule for a fever, wherever Mina gives it: the Guide, Ask, what Ask's model
/// reads, and the sheet where the number is typed.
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

    // MARK: The Guide

    /// 101 °F at four months: the only line about a fever was for a baby under three months.
    func testTheGuideHasALineForAFeverFromThreeToSixMonths() {
        for days in [100, 120, 150, 178] {
            let lines = guide(days: days)
            XCTAssertEqual(lines[0], "Rectal temperature of 100.4°F (38°C) or higher from 3 to 6 months old: call her pediatrician within 24 hours. Higher than 104°F (40°C): call her pediatrician now.")
            XCTAssertEqual(Array(lines.dropFirst()), Array(Guidance.callTheDoctor.dropFirst()), "the rest is as it was")
            for question in ["she has a fever", "she's 38.5", "101.2 is that ok"] {
                XCTAssertEqual(AskSafety.help(for: question, stage: Guidance.stage(forAgeDays: days)), [lines[0]], question)
            }
        }
        for days in [0, 5, 20, 60, 88] { XCTAssertEqual(guide(days: days), Guidance.callTheDoctor, "\(days) days") }
        XCTAssertEqual(HelpRegion.unitedStates.whenToGetHelp(nil), Guidance.callTheDoctor, "no birthday is a newborn")
    }

    func testAVeryHighFeverIsACallNowFromSixMonthsToo() {
        for days in [190, 400, 900, 1500] {
            let line = guide(days: days)[1]
            XCTAssertTrue(line.hasPrefix("Call her pediatrician about fever, and now if it's higher than 104°F (40°C). "), line)
            XCTAssertTrue(line.contains("persistent vomiting or blood in stool") && line.contains("now about dehydration"), "the rest is as it was")
            XCTAssertEqual(AskSafety.help(for: "she has a fever", stage: Guidance.stage(forAgeDays: days)), [line])
        }
    }

    func testTheFeverPageIsAmongTheSources() {
        XCTAssertTrue(Guidance.sources.contains { $0.url.hasPrefix("https://www.healthychildren.org/") && $0.url.hasSuffix("symptom=Fever") })
    }

    // MARK: The sheet

    /// "Call her pediatrician about a fever", at 105 °F as at 100.4.
    func testAReadingAbove104IsACallNow() {
        for days in [100, 150, 200, 400, 900, 1500] {
            for reading in [104.1, 105, 107, 40.1, 41] { XCTAssertEqual(advice(reading, days: days), "A fever higher than 104°F (40°C): call her pediatrician now.", "\(reading), \(days) days") }
            for reading in [100.4, 103, 104, 38, 40] { XCTAssertNotEqual(advice(reading, days: days), advice(105, days: days), "\(reading): the page says higher than 104") }
        }
        for days in [0, 40, 88, nil] { XCTAssertEqual(advice(105, days: days), Guidance.feverUnderThreeMonths, "already right away, day or night") }
    }

    func testTheSheetSaysWhatTheGuideSaysAtHerAge() throws {
        for reading in [100.4, 103, 104, 38, 40] {
            for days in [0, 60, 88] { XCTAssertEqual(advice(reading, days: days), guide(days: days)[0]) }
            for days in [100, 178] { XCTAssertEqual(advice(reading, days: days), guide(days: days)[0]) }
            for days in [190, 400, 900] { XCTAssertEqual(advice(reading, days: days), "Call her pediatrician about a fever, and now if it's higher than 104°F (40°C).") }
        }
        // Around three months, whatever month she was born in.
        for offset in 0..<366 {
            let birth = try XCTUnwrap(calendar.date(byAdding: .day, value: -offset, to: now))
            for days in 86...95 {
                let date = try XCTUnwrap(calendar.date(byAdding: .day, value: days, to: birth))
                XCTAssertEqual(TemperatureAdvice.text(typed: 101, birthDate: birth, on: date), HelpRegion.unitedStates.whenToGetHelp(Guidance.stage(birthDate: birth, on: date))[0], "\(birth), \(days) days")
            }
        }
    }

    // MARK: Under the arm

    /// 99.5 °F under a five-week-old's arm is a fever, and the sheet said nothing.
    func testUnderThreeMonthsAReadingUnderHerArmIsAFeverFrom99() throws {
        let line = "Under her arm, 99°F (37.2°C) or higher counts as a fever. Under 3 months old: call right away, day or night. Don't give her fever medicine before she's been seen."
        for days in [0, 5, 35, 60, 88, nil] {
            for reading in [99, 99.5, 100.3, 37.2, 37.5, 37.9] { XCTAssertEqual(advice(reading, days: days), line, "\(reading), \(days ?? -1) days") }
            for reading in [98.9, 98.6, 97, 37.1, 37, 36.5] { XCTAssertNil(advice(reading, days: days), "\(reading), \(days ?? -1) days") }
            for reading in [100.4, 38] { XCTAssertEqual(advice(reading, days: days), Guidance.feverUnderThreeMonths, "however it was taken") }
        }
        // What to do is the Guide's own.
        XCTAssertTrue(Guidance.feverUnderThreeMonths.hasSuffix(try XCTUnwrap(line.range(of: "all right away").map { String(line[$0.lowerBound...]) })))
        for days in [95, 200, 900] { for reading in [99, 100.3, 37.2, 37.9] { XCTAssertNil(advice(reading, days: days)) } }
    }

    /// Nobody is asked how it was taken, so nothing else may call it a fever.
    func testItIsStillNoFeverAnywhereElse() {
        for reading in [99.5, 100.3, 37.5, 37.9] { XCTAssertFalse(EntryInput.isFever(typed: reading)) }
        let entry = looseEntry(.temperature, at: now) { $0.temperatureC = 37.5 }
        XCTAssertFalse(PartnerAlerts.mustBeTold(entry))
    }

    // MARK: What Ask's model reads

    func testTheModelReadsTheRuleForHerAge() throws {
        func help(days: Int) throws -> String {
            let text = AskContext.build(babyName: "Mia", birthDate: born(days: days), entries: [], unit: .ounces, now: now)
            return try XCTUnwrap(text.components(separatedBy: "\n").first { $0.hasPrefix("When to get help: ") })
        }
        let newborn = try help(days: 40), infant = try help(days: 120), older = try help(days: 400)
        XCTAssertTrue(newborn.hasPrefix("When to get help: Rectal 100.4°F (38°C) or higher under 3 months: call right away, day or night, before any fever medicine. After day 5"), newborn)
        XCTAssertTrue(infant.hasPrefix("When to get help: Rectal 100.4°F (38°C) or higher: pediatrician within 24 hours. Higher than 104°F (40°C): pediatrician now. After day 5"), infant)
        XCTAssertFalse(infant.contains("under 3 months"))
        XCTAssertTrue(older.contains("about fever, and now if it's higher than 104°F (40°C)"), older)
    }
}
