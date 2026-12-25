import XCTest
@testable import Mina

/// "At least 3 to 4" dirty diapers a day is the AAP's number for breastfed babies. On formula it is one, and those
/// parents read "1 of 3 · short today" every evening until day 14.
final class FormulaDiaperGoalTests: XCTestCase {
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 15) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))! }

    private func row(dirty: Int, fedBy kinds: [EntryKind] = [.bottle], ageDays: Int = 9, now: Date? = nil, custom: [Goal.Kind: Double] = [:]) -> Goal? {
        let now = now ?? at(21, 30)
        var entries = kinds.flatMap { kind in [looseEntry(kind, at: at(9, day: 14)), looseEntry(kind, at: at(3))] }
        entries += (0..<dirty).map { index in looseEntry(.diaper, at: at(1 + index)) { $0.diaper = .dirty } }
        let goals = Goals.evaluate(summary: DaySummary(entries: entries, day: now, now: now), lastFeed: at(3), stage: Guidance.stage(forAgeDays: ageDays), ageDays: ageDays,
                                   onlyBottles: NewbornLog(entries, now: now).onlyBottles, custom: custom, now: now)
        return goals.first { $0.kind == .dirty }
    }

    func testOneADayOnBottlesIsNotShort() {
        for ageDays in [4, 9, 13] {
            let one = row(dirty: 1, ageDays: ageDays)
            XCTAssertEqual(one?.detail, "1 today · 1 or more on formula, 3 or more on breast milk")
            XCTAssertEqual(one?.status, .onTrack)
            XCTAssertEqual(row(dirty: 2, ageDays: ageDays)?.status, .onTrack)
        }
        XCTAssertEqual(row(dirty: 1, ageDays: 2)?.detail, "1 today · 1 or more on formula, 2 or more on breast milk")
        XCTAssertEqual(row(dirty: 0, now: at(14))?.detail, "0 today · 1 or more on formula, 3 or more on breast milk")
    }

    /// The bottles may hold pumped milk, and then three is what she should have: one is no goal met.
    func testNorIsItDone() {
        XCTAssertNotEqual(row(dirty: 1)?.status, .done)
        XCTAssertEqual(row(dirty: 1)?.target, 3)
        XCTAssertEqual(row(dirty: 3)?.detail, "3 of 3 · done")
    }

    /// None by the evening is short of either number.
    func testNoneAtAllIsShort() {
        XCTAssertEqual(row(dirty: 0)?.detail, "0 of 3 · short today")
        XCTAssertEqual(row(dirty: 0)?.status, .short)
    }

    func testBreastMilkKeepsItsNumber() {
        for kinds in [[EntryKind.nursing], [.bottle, .nursing], [.bottle, .pumping], [.bottle, .stash], [.solid]] {
            XCTAssertEqual(row(dirty: 1, fedBy: kinds)?.detail, "1 of 3 · short today", "\(kinds)")
        }
    }

    func testTheirOwnNumberAndLaterWeeksAreAsBefore() {
        XCTAssertEqual(row(dirty: 1, custom: [.dirty: 4])?.detail, "1 of 4 · short today")
        XCTAssertEqual(row(dirty: 1, ageDays: 14)?.detail, "1 of 1 · done")
        XCTAssertEqual(row(dirty: 1, ageDays: 1)?.detail, "1 of 1 · done")
    }

    func testTheGuideHasBothNumbers() {
        for ageDays in [4, 9] { XCTAssertTrue(Guidance.stage(forAgeDays: ageDays).diapers.contains { $0.contains("3–4") && $0.contains("on formula, at least 1") }, "\(ageDays) days") }
    }
}
