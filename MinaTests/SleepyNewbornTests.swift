import XCTest
@testable import Mina

/// "16h 30m of 16h · done", with a check mark, for a baby of five days who had slept through half her feeds.
final class SleepyNewbornTests: XCTestCase {
    private func at(_ hour: Double) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 15))!.addingTimeInterval(hour * 3600) }

    private func row(slept: Double, feeds: Int, hoursSinceFeed: Double? = 2, ageDays: Int = 5, now: Date? = nil, custom: [Goal.Kind: Double] = [:]) -> Goal? {
        let now = now ?? at(20)
        var summary = DaySummary()
        (summary.feeds, summary.sleepSeconds) = (feeds, slept * 3600)
        return Goals.evaluate(summary: summary, lastFeed: hoursSinceFeed.map { now.addingTimeInterval(-$0 * 3600) }, stage: Guidance.stage(forAgeDays: ageDays), ageDays: ageDays, custom: custom, now: now)
            .first { $0.kind == .sleep }
    }

    func testLongSleepWithTooFewFeedsIsNotDone() {
        for ageDays in [0, 2, 5, 9, 13] {
            let few = row(slept: 16.5, feeds: 4, ageDays: ageDays)
            XCTAssertEqual(few?.detail, "16h 30m · feeds come first: wake her for them", "\(ageDays) days")
            XCTAssertEqual(few?.status, .behind)
            XCTAssertEqual(row(slept: 16.5, feeds: 8, hoursSinceFeed: 4, ageDays: ageDays)?.status, .behind, "four hours without one")
        }
        XCTAssertEqual(row(slept: 16.5, feeds: 0, hoursSinceFeed: nil)?.status, .behind, "none at all")
        XCTAssertEqual(row(slept: 16.5, feeds: 4, custom: [.feeds: 4, .sleep: 12])?.status, .behind, "the Guide's count, not her parents' own")
    }

    /// Eight a day are 6.7 by eight in the evening: six is still on pace.
    func testOneWhoEatsEnoughHasSleptEnough() {
        XCTAssertEqual(row(slept: 16.5, feeds: 6)?.detail, "16h 30m of 16h · done")
        XCTAssertEqual(row(slept: 16.5, feeds: 10)?.status, .done)
        XCTAssertEqual(row(slept: 16.5, feeds: 6, hoursSinceFeed: 3.9)?.status, .done)
    }

    func testNotEnoughSleepAndLaterWeeksAreAsBefore() {
        XCTAssertEqual(row(slept: 10, feeds: 2)?.detail, "10h of 16h · a bit behind")
        XCTAssertEqual(row(slept: 16.5, feeds: 3, hoursSinceFeed: 6, ageDays: 14)?.detail, "16h 30m of 15h · done")
    }
}
