import XCTest
@testable import Mina

/// A guess about the future has to stop once it's well behind.
final class SpentPredictionTests: XCTestCase {
    private let last = Date(timeIntervalSince1970: 1_780_000_000)
    private var threeHourly: [Date] { (0..<9).map { last.addingTimeInterval(-Double($0) * 3 * 3600) } }

    private func feed(hoursLater hours: Double) -> FeedPrediction? {
        Predictor.nextFeed(feedTimes: threeHourly, stage: Guidance.stage(forAgeDays: 40), now: last.addingTimeInterval(hours * 3600))
    }

    func testALateFeedIsStillExpectedAtTheSameTime() throws {
        for hours in [0, 2, 3.5, 5.9] {
            XCTAssertEqual(try XCTUnwrap(feed(hoursLater: hours)).expectedAt, last.addingTimeInterval(3 * 3600), "\(hours) h after the last feed")
        }
        let now = last.addingTimeInterval(4.5 * 3600)
        let expected = try XCTUnwrap(feed(hoursLater: 4.5)).expectedAt
        XCTAssertEqual("Next feed " + Predictor.phrase(for: expected, now: now), "Next feed was expected 1h 30m ago")
    }

    func testAFeedPredictionStopsWhenTheOneAfterItIsDue() {
        XCTAssertNil(feed(hoursLater: 6))
        XCTAssertNil(feed(hoursLater: 9), "this read “Next feed 6h ago”")
    }

    func testTheAgeNormIsSpentTheSameWay() {
        let stage = Guidance.stage(forAgeDays: 20)   // 7–10 feeds a day: every 2h 49m
        XCTAssertNotNil(Predictor.nextFeed(feedTimes: [last], stage: stage, now: last.addingTimeInterval(5.5 * 3600)))
        XCTAssertNil(Predictor.nextFeed(feedTimes: [last], stage: stage, now: last.addingTimeInterval(5.7 * 3600)))
    }

    func testANapWindowDoesNotStayOpenAllDay() {
        func nap(_ minutes: Double) -> NapPrediction? { Predictor.nextNap(lastWake: last, ageDays: 100, now: last.addingTimeInterval(minutes * 60)) }
        XCTAssertEqual(nap(30)?.expectedAt, last.addingTimeInterval(105 * 60))
        XCTAssertNotNil(nap(240), "awake for four hours happens")
        XCTAssertNil(nap(315))
        XCTAssertNil(nap(12 * 60), "a night wake at 3 AM with nothing logged since")
    }
}
