import XCTest
@testable import Mina

/// The day's one warning is the guide's. A number a parent set moves the rings,
/// never what is worth a call.
final class GoalWarningTests: XCTestCase {
    private var saved: [Goal.Kind: Double] = [:]
    private let night = Calendar.current.date(bySettingHour: 22, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!

    override func setUp() { saved = Goals.custom(); Goals.setCustom([:]) }
    override func tearDown() { Goals.setCustom(saved) }

    private func goals(_ ageDays: Int, wet: Int = 8, hoursSinceFeed: Double = 1) -> [Goal] {
        var summary = DaySummary()
        summary.wet = wet; summary.diapers = wet
        return Goals.evaluate(summary: summary, lastFeed: night.addingTimeInterval(-hoursSinceFeed * 3600), stage: Guidance.stage(forAgeDays: ageDays), ageDays: ageDays, unit: .ounces, now: night)
    }

    private func warning(_ ageDays: Int, wet: Int = 8, hoursSinceFeed: Double = 1) -> String? {
        Goals.concern(goals(ageDays, wet: wet, hoursSinceFeed: hoursSinceFeed), ageDays: ageDays)
    }

    private let sixWet = "Fewer than 6 wet diapers after day 5 is worth a call to the pediatrician."
    private let everyFourHours = "Newborns should be woken to feed every 4 hours until they're back to birth weight."

    /// "Set my own goals", turned on at day 2 to change the feeds, kept that day's three wet diapers for good.
    func testGoalsSetOnDayTwoDoNotSilenceDayTen() throws {
        var set = Goals.targets(for: Guidance.stage(forAgeDays: 2), ageDays: 2)
        set[.feeds] = 10
        Goals.setCustom(set)
        XCTAssertEqual(warning(10, wet: 3), sixWet)
        let row = try XCTUnwrap(goals(10, wet: 3).first { $0.kind == .wet })
        XCTAssertEqual(row.detail, "3 of 3 · done", "the ring keeps to their number")
        XCTAssertEqual(row.status, .done)
        XCTAssertNil(warning(10, wet: 6))
    }

    /// Nor does one make the guide say what it doesn't.
    func testAHigherGoalIsNoWarning() throws {
        Goals.setCustom([.wet: 9])
        XCTAssertNil(warning(10, wet: 7))
        XCTAssertEqual(try XCTUnwrap(goals(10, wet: 7).first { $0.kind == .wet }).status, .short)
        XCTAssertEqual(warning(10, wet: 5), sixWet, "not 9")
        XCTAssertEqual(warning(100, wet: 5), sixWet, "the number in When to get help, at every age it is for")
    }

    /// Not before nine in the evening, nor outside the ages it is meant for.
    func testWhenItIsSaidIsAsBefore() {
        Goals.setCustom([.wet: 1])
        XCTAssertNil(warning(4, wet: 1))
        XCTAssertNotNil(warning(5, wet: 1))
        XCTAssertNotNil(warning(182, wet: 1))
        XCTAssertNil(warning(183, wet: 1))
        var summary = DaySummary(); summary.wet = 1; summary.diapers = 1
        let evening = night.addingTimeInterval(-2 * 3600)
        let early = Goals.evaluate(summary: summary, lastFeed: evening, stage: Guidance.stage(forAgeDays: 10), ageDays: 10, now: evening)
        XCTAssertNil(Goals.concern(early, ageDays: 10))
        summary.coveredFrom = night.addingTimeInterval(-3600)
        let firstDay = Goals.evaluate(summary: summary, lastFeed: night, stage: Guidance.stage(forAgeDays: 10), ageDays: 10, now: night)
        XCTAssertNil(Goals.concern(firstDay, ageDays: 10), "an hour after Mina was installed")
    }

    /// It read "every 6 hours", in the guide's name, and came that late. Goals are the
    /// phone's: eight hours set for a toddler held for the newborn as well.
    func testALongerFeedGapDoesNotHoldTheWarningBack() throws {
        XCTAssertNil(warning(5, hoursSinceFeed: 3.9))
        XCTAssertEqual(warning(5, hoursSinceFeed: 4), everyFourHours)
        Goals.setCustom([.feedGap: 8])
        XCTAssertNil(warning(5, hoursSinceFeed: 3.9))
        XCTAssertEqual(warning(5, hoursSinceFeed: 4), everyFourHours)
        XCTAssertEqual(try XCTUnwrap(goals(5, hoursSinceFeed: 4).first { $0.kind == .feedGap }).status, .onTrack, "their own limit, on the row")
        XCTAssertNil(warning(14, hoursSinceFeed: 6))
    }

    func testAShorterFeedGapWarnsNoEarlier() throws {
        Goals.setCustom([.feedGap: 3])
        XCTAssertEqual(try XCTUnwrap(goals(5, hoursSinceFeed: 3.5).first { $0.kind == .feedGap }).status, .short, "their own limit, on the row")
        XCTAssertNil(warning(5, hoursSinceFeed: 3.5))
        XCTAssertEqual(warning(5, hoursSinceFeed: 4), everyFourHours)
    }

    /// The idea of the day waits for every warning, also one no ring shows.
    func testAnIdeaWaitsForAWarningNoRingShows() {
        Goals.setCustom([.feeds: 1, .volume: 100, .wet: 3, .dirty: 0, .sleep: 8])
        func hasRoom(_ goals: [Goal]) -> Bool { DailyIdea.hasRoom(isAlarmWaiting: false, feedDue: nil, goals: goals.filter { $0.kind == .wet }, entries: [], now: night) }
        XCTAssertFalse(hasRoom(goals(10, wet: 3)))
        XCTAssertTrue(hasRoom(goals(10, wet: 6)))
    }
}
