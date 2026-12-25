import XCTest
@testable import Mina

final class PredictionGapTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private let fourMonths = Guidance.stage(forAgeDays: 130)   // 5–6 feeds a day

    private func feeds(_ count: Int, everyHours hours: Double, daysAgo: Double) -> [Date] {
        (0..<count).map { now.addingTimeInterval(-daysAgo * 86_400 - Double($0) * hours * 3600) }
    }

    func testTheFirstFeedAfterMonthsAwayUsesHerAgeNow() throws {
        let newborn = feeds(8, everyHours: 2, daysAgo: 100)
        let prediction = try XCTUnwrap(Predictor.nextFeed(feedTimes: [now] + newborn, stage: fourMonths, now: now))
        XCTAssertEqual(prediction.interval, 86_400 / 5.5, accuracy: 1)
        XCTAssertTrue(prediction.basis.hasPrefix("typical for"), prediction.basis)
        XCTAssertNil(Predictor.nextFeed(feedTimes: [now] + newborn, stage: Guidance.stage(forAgeDays: 400), now: now), "no norm to fall back on after six months")
    }

    func testThreeNewGapsAreEnoughToLearnFrom() throws {
        let times = feeds(4, everyHours: 4, daysAgo: 0) + feeds(8, everyHours: 2, daysAgo: 100)
        let prediction = try XCTUnwrap(Predictor.nextFeed(feedTimes: times, stage: fourMonths, now: now))
        XCTAssertEqual(prediction.interval, 4 * 3600, accuracy: 1)
        XCTAssertEqual(prediction.basis, "her last 4 feeds")
    }

    func testAMissedDayKeepsTheRhythm() throws {
        let times = feeds(2, everyHours: 3, daysAgo: 0) + feeds(7, everyHours: 3, daysAgo: 1.5)
        XCTAssertEqual(try XCTUnwrap(Predictor.nextFeed(feedTimes: times, stage: fourMonths, now: now)).interval, 3 * 3600, accuracy: 1)
    }
}
