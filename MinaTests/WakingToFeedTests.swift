import XCTest
@testable import Mina

/// "Until they're back to birth weight": how long Mina says to wake her. Leo was born on March 3, 2026 at 3,500 g.
final class WakingToFeedTests: XCTestCase {
    /// `day` 0 is the birthday.
    private func at(_ day: Int, _ hour: Int = 12) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 3 + day, hour: hour))! }
    private var birth: BirthWeight { BirthWeight(grams: 3500, at: at(0, 6), isFromHerBirthday: true) }

    private func concern(day: Int, hoursSinceFeed: Double = 4.5, weighed: Double? = nil, on weighedDay: Int = 0, birth: BirthWeight? = nil) -> String? {
        let now = at(day, 15), stage = Guidance.stage(forAgeDays: day)
        let goals = Goals.evaluate(summary: DaySummary(), lastFeed: now.addingTimeInterval(-hoursSinceFeed * 3600), stage: stage, ageDays: day, weightGrams: weighed, weighedAt: weighed.map { _ in at(weighedDay) }, birth: birth, now: now)
        return Goals.concern(goals, ageDays: day)
    }

    private let goesOn = "Newborns should be woken to feed every 4 hours until they're back to birth weight, and by her last weight she isn't yet."

    func testWakingHerGoesOnUntilTheWeightsSaySheIsBack() {
        XCTAssertEqual(concern(day: 13), "Newborns should be woken to feed every 4 hours until they're back to birth weight.")
        XCTAssertEqual(concern(day: 16, weighed: 3400, on: 15, birth: birth), goesOn)
        XCTAssertNil(concern(day: 16, hoursSinceFeed: 3.5, weighed: 3400, on: 15, birth: birth))
        XCTAssertNil(concern(day: 16, weighed: 3550, on: 15, birth: birth), "she is back")
    }

    /// With nothing to go by it stops at two weeks, as it did.
    func testItStopsWhenTheWeightsSayNothing() {
        XCTAssertNil(concern(day: 16))
        XCTAssertNil(concern(day: 16, weighed: 3400, on: 15), "no birth weight")
        XCTAssertNil(concern(day: 16, weighed: 3300, on: 3, birth: birth), "every newborn has lost some by day 3")
        XCTAssertNil(concern(day: 40, weighed: 3400, on: 11, birth: birth), "29 days ago")
        XCTAssertEqual(concern(day: 39, weighed: 3400, on: 11, birth: birth), goesOn)
    }

    /// The ring too, not only the line under it.
    func testTheLongestGapIsFourHoursUntilThen() {
        func gap(_ grams: Double) -> Double? { Goals.targets(for: Guidance.stage(forAgeDays: 16), ageDays: 16, weightGrams: grams, weighedAt: at(15), birth: birth, now: at(16))[.feedGap] }
        XCTAssertEqual(gap(3400), 4)
        XCTAssertEqual(gap(3600), 5)
    }
}
