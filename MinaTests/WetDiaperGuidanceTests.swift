import XCTest
@testable import Mina

/// The wet-diaper goal and the guide's own day-by-day notes give one number.
final class WetDiaperGuidanceTests: XCTestCase {
    func testTheFirstWeekClimbsTheWayTheGuideSays() {
        let notes = Guidance.stages.prefix(2).flatMap(\.diapers).joined(separator: " ")
        for text in ["Day 1: at least 1 wet", "Day 2: 2 wet", "Day 3: 3 wet", "Day 4: 4 wet", "From day 5: 6 or more"] {
            XCTAssertTrue(notes.contains(text), text)
        }
        let saved = Goals.custom()
        Goals.setCustom([:]); defer { Goals.setCustom(saved) }
        let byDay = (0...8).map { Goals.targets(for: Guidance.stage(forAgeDays: $0), ageDays: $0)[.wet] }
        XCTAssertEqual(byDay, [1, 2, 3, 4, 6, 6, 6, 6, 6])
    }

    func testFourWetOnDaySixIsNotDone() throws {
        let saved = Goals.custom()
        Goals.setCustom([:]); defer { Goals.setCustom(saved) }
        var summary = DaySummary(); summary.wet = 4
        let night = try XCTUnwrap(Calendar.current.date(bySettingHour: 22, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000)))
        let goals = Goals.evaluate(summary: summary, lastFeed: night, stage: Guidance.stage(forAgeDays: 5), ageDays: 5, unit: .ounces, now: night)
        XCTAssertEqual(goals.first { $0.kind == .wet }?.status, .short)
        XCTAssertEqual(Goals.concern(goals, ageDays: 5), "Fewer than 6 wet diapers after day 5 is worth a call to the pediatrician.")
    }

    func testOtherAgesKeepTheirStage() {
        // The AAP names fewer than six as a sign of dehydration in infants, not only newborns.
        for days in [20, 45, 60, 100, 182] { XCTAssertEqual(Guidance.stage(forAgeDays: days).wetDiapers(ageDays: days), 6) }
        XCTAssertEqual(Guidance.stage(forAgeDays: 4).wetDiapers(ageDays: nil), 4, "reading ahead shows the stage's own range")
        XCTAssertNil(Guidance.stage(forAgeDays: 200).wetDiapers(ageDays: 200))
    }
}
