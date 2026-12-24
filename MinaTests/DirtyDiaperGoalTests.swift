import XCTest
@testable import Mina

/// The dirty-diaper goal follows what each stage of the guide says is normal.
final class DirtyDiaperGoalTests: XCTestCase {
    private func target(_ ageDays: Int) -> Double? {
        Goals.targets(for: Guidance.stage(forAgeDays: ageDays), ageDays: ageDays)[.dirty]
    }

    func testTheGoalEasesWhenTheGuideDoes() {
        XCTAssertTrue(Guidance.stage(forAgeDays: 13).diapers[0].contains("3–4+ dirty a day"))
        XCTAssertTrue(Guidance.stage(forAgeDays: 14).diapers[0].contains("some breastfed babies go once a day"))
        XCTAssertEqual([4, 7, 13].map(target), [3, 3, 3])
        XCTAssertEqual([14, 20, 27].map(target), [1, 1, 1])
        XCTAssertNil(target(28), "month 2: every few days can be fine")
    }

    /// `ageDays` 0 is day 1. Three was asked for from birth, when one is normal.
    func testTheGoalClimbsOverTheFirstDays() {
        XCTAssertTrue(Guidance.stage(forAgeDays: 0).diapers[0].contains("Day 1: at least 1 wet and 1 stool"))
        XCTAssertEqual((0...4).map(target), [1, 1, 2, 2, 3])
    }

    func testOneDirtyDiaperIsADoneDayInWeekThree() throws {
        var summary = DaySummary(); summary.dirty = 1
        let night = try XCTUnwrap(Calendar.current.date(bySettingHour: 22, minute: 0, second: 0, of: .now))
        func goal(_ ageDays: Int) throws -> Goal {
            try XCTUnwrap(Goals.evaluate(summary: summary, lastFeed: nil, stage: Guidance.stage(forAgeDays: ageDays), ageDays: ageDays, now: night).first { $0.kind == .dirty })
        }
        XCTAssertEqual(try goal(20).detail, "1 of 1 · done", "was “1 of 3 · short today”")
        XCTAssertEqual(try goal(10).detail, "1 of 3 · short today")
    }

    func testAParentsOwnTargetStays() {
        let saved = Goals.custom()
        defer { Goals.setCustom(saved) }
        Goals.setCustom([.dirty: 4])
        XCTAssertEqual(target(20), 4)
    }
}
