import XCTest
@testable import Mina

/// Today's guess at the next feed, and the alarm that follows it, held against the Guide.
final class NewbornNextFeedTests: XCTestCase {
    private func at(_ hour: Int) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 15, hour: hour))! }

    /// A sleepy baby fed every five and a half hours: Today expected the next feed then, and the alarm that follows her rhythm rang then.
    func testTheNextFeedIsNeverLaterThanTheGuideWakesHer() throws {
        let now = at(12), sleepy = (0..<6).map { now.addingTimeInterval(-1800 - Double($0) * 5.5 * 3600) }
        for day in [1, 3, 5, 8, 13, 14] {
            let next = try XCTUnwrap(Predictor.nextFeed(feedTimes: sleepy, stage: Guidance.stage(forAgeDays: day - 1), now: now))
            XCTAssertEqual(next.interval, 4 * 3600, "day \(day)")
            XCTAssertEqual(next.expectedAt, sleepy[0].addingTimeInterval(4 * 3600))
            XCTAssertEqual(next.basis, "the Guide for newborns")
        }
        let later = try XCTUnwrap(Predictor.nextFeed(feedTimes: sleepy, stage: Guidance.stage(forAgeDays: 14), now: now))
        XCTAssertEqual(later.interval, 5.5 * 3600, "from two weeks she sets it")
        let often = (0..<6).map { now.addingTimeInterval(-1800 - Double($0) * 2.5 * 3600) }
        let usual = try XCTUnwrap(Predictor.nextFeed(feedTimes: often, stage: Guidance.stage(forAgeDays: 4), now: now))
        XCTAssertEqual(usual.interval, 2.5 * 3600)
        XCTAssertEqual(usual.basis, "her last 6 feeds")
    }

    /// Goals and Today say four hours until she is two weeks old. The Guide's second week had nothing on waking her.
    func testEveryStageUntilTwoWeeksSaysWhenToWakeHer() {
        for stage in Guidance.stages where stage.ageDays.upperBound < 14 {
            XCTAssertTrue(stage.feeding.contains { $0.range(of: "wak(e|ing) her", options: [.regularExpression, .caseInsensitive]) != nil && $0.contains("birth weight") }, stage.id)
        }
    }
}
