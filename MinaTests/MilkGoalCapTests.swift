import XCTest
@testable import Mina

/// The milk goal must not ask for more than the guide says to call about.
final class MilkGoalCapTests: XCTestCase {
    private let mostML = 32 * VolumeUnit.millilitersPerOunce

    private func target(kilos: Double, ageDays: Int) -> Double? {
        Goals.targets(for: Guidance.stage(forAgeDays: ageDays), ageDays: ageDays, weightGrams: kilos * 1000)[.volume]
    }

    func testTheWeightRuleStopsWhereTheGuideSaysToCall() throws {
        XCTAssertTrue(Guidance.stage(forAgeDays: 60).feeding.contains { $0.contains("more than 32 oz is worth mentioning to the doctor") }, "the line the cap comes from")
        XCTAssertEqual(try XCTUnwrap(target(kilos: 4, ageDays: 30)), 600, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(target(kilos: 6.3, ageDays: 110)), 945, accuracy: 0.001, "just under 32 oz")
        XCTAssertEqual(try XCTUnwrap(target(kilos: 7.5, ageDays: 150)), mostML, accuracy: 0.001, "was 1,125 ml, 38 oz")
    }

    func testThirtyTwoOuncesIsDone() throws {
        let stage = Guidance.stage(forAgeDays: 150)
        var summary = DaySummary(); summary.bottleML = mostML
        let goals = Goals.evaluate(summary: summary, lastFeed: nil, stage: stage, ageDays: 150, weightGrams: 7500, unit: .ounces)
        let milk = try XCTUnwrap(goals.first { $0.kind == .volume })
        XCTAssertEqual(milk.status, .done)
        XCTAssertEqual(milk.detail, "32 oz of 32 oz · done")
    }

    func testAParentsOwnTargetIsNotCapped() {
        let saved = Goals.custom()
        defer { Goals.setCustom(saved) }
        Goals.setCustom([.volume: 1200])
        XCTAssertEqual(target(kilos: 7.5, ageDays: 150), 1200)
    }
}
