import XCTest
@testable import Mina

/// Settings → Daily goals keeps the numbers a parent changed. The rest go on
/// following her age: all six used to be saved the moment it was turned on.
final class OwnGoalsTests: XCTestCase {
    private var saved: [Goal.Kind: Double] = [:]

    override func setUp() { saved = Goals.custom(); Goals.setCustom([:]) }
    override func tearDown() { Goals.setCustom(saved) }

    private func guide(_ ageDays: Int, weightGrams: Double? = nil) -> [Goal.Kind: Double] {
        Goals.guideTargets(for: Guidance.stage(forAgeDays: ageDays), ageDays: ageDays, weightGrams: weightGrams)
    }
    private func targets(_ ageDays: Int) -> [Goal.Kind: Double] { Goals.targets(for: Guidance.stage(forAgeDays: ageDays), ageDays: ageDays) }

    func testFeedsChangedOnDayTwoLeaveTheRestToHerAge() {
        Goals.change(.feeds, to: 10, from: guide(2), unit: .ounces)
        XCTAssertEqual(Goals.custom(), [.feeds: 10])
        XCTAssertEqual(targets(2)[.wet], 3)
        XCTAssertEqual(targets(10)[.wet], 6, "it stayed 3")
        XCTAssertEqual(targets(10)[.feeds], 10)
        XCTAssertEqual(targets(40)[.dirty], nil)
    }

    func testANumberPutBackFollowsHerAgeAgain() {
        for feeds in [9.0, 10, 9, 8] { Goals.change(.feeds, to: feeds, from: guide(10), unit: .ounces) }
        XCTAssertEqual(Goals.custom(), [:])
    }

    /// 640 ml is shown as 22 oz, which is 651 ml: not a change.
    func testMilkIsComparedTheWayItIsShown() throws {
        let default22 = guide(20, weightGrams: 640 / 0.15)
        XCTAssertEqual(Goals.shown(try XCTUnwrap(default22[.volume]), .volume, unit: .ounces), 22)
        Goals.change(.volume, to: 23, from: default22, unit: .ounces)
        XCTAssertEqual(try XCTUnwrap(Goals.custom()[.volume]), 23 * VolumeUnit.millilitersPerOunce, accuracy: 0.001)
        Goals.change(.volume, to: 22, from: default22, unit: .ounces)
        XCTAssertEqual(Goals.custom(), [:])
        Goals.change(.volume, to: 650, from: default22, unit: .milliliters)
        XCTAssertEqual(Goals.custom(), [.volume: 650])
    }

    /// A set from 1.1.1 or an earlier build holds all six. Nobody can tell which were meant.
    func testASavedSetStaysAndChangesOneAtATime() {
        let old: [Goal.Kind: Double] = [.feeds: 8, .volume: 600, .wet: 3, .dirty: 3, .sleep: 16, .feedGap: 4]
        Goals.setCustom(old)
        XCTAssertEqual(targets(10), old)
        Goals.change(.wet, to: 4, from: guide(10), unit: .ounces)
        XCTAssertEqual(Goals.custom(), old.merging([.wet: 4]) { $1 }, "feeds and dirty are what her age gives today, and stay")
    }

    /// From six months her age gives no milk, feeds or diapers: one a parent sets is all there is.
    func testPastSixMonthsOnlyWhatWasSetIsAGoal() {
        XCTAssertEqual(Set(guide(240).keys), [.sleep])
        Goals.change(.volume, to: 24, from: guide(240), unit: .ounces)
        XCTAssertEqual(Set(targets(240).keys), [.sleep, .volume])
    }
}
