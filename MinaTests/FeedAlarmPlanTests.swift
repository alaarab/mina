import XCTest
@testable import Mina

/// The cases that decide whether a parent is woken, at 3 AM, on the right phone.
final class FeedAlarmPlanTests: XCTestCase {
    private let feed = Date(timeIntervalSince1970: 1_780_000_000)
    private var due: Date { feed.addingTimeInterval(3 * 3600) }

    private func need(_ change: (inout FeedAlarmPlan.Need) -> Void = { _ in }) -> FeedAlarmPlan.Need {
        var need = FeedAlarmPlan.Need(feed: feed, due: due)
        change(&need)
        return need
    }
    private var armed: FeedAlarmPlan.Armed { .init(feed: feed, ringsAt: due, isScheduled: true) }
    private func after(_ minutes: Double) -> Date { feed.addingTimeInterval(minutes * 60) }

    func testAFeedArmsOnceAndARefreshLeavesItAlone() {
        XCTAssertEqual(FeedAlarmPlan.step(for: need(), armed: .init(), now: after(1)), .arm(due))
        XCTAssertEqual(FeedAlarmPlan.step(for: need(), armed: armed, now: after(60)), .keep)
        XCTAssertEqual(FeedAlarmPlan.step(for: need(), armed: armed, now: due.addingTimeInterval(-30)), .keep,
                       "a refresh seconds before it rings must not take it away")
    }

    func testNewerEditedAndDeletedFeedsMoveIt() {
        let later = need { $0.feed = self.after(90); $0.due = self.after(270) }
        XCTAssertEqual(FeedAlarmPlan.step(for: later, armed: armed, now: after(91)), .arm(after(270)))
        let earlier = need { $0.feed = self.after(-30); $0.due = self.after(150) }
        XCTAssertEqual(FeedAlarmPlan.step(for: earlier, armed: armed, now: after(10)), .arm(after(150)))
        let longAgo = need { $0.feed = self.after(-600); $0.due = self.after(-420) }
        XCTAssertEqual(FeedAlarmPlan.step(for: longAgo, armed: armed, now: after(10)), .clear)
        XCTAssertEqual(FeedAlarmPlan.step(for: .init(), armed: armed, now: after(10)), .clear, "no feeds, or the alarm is off")
    }

    func testOnlyThePhoneOnAtRingTimeRings() {
        let theirs = need { $0.onDutyThen = false }
        XCTAssertEqual(FeedAlarmPlan.step(for: theirs, armed: .init(), now: after(1)), .clear)
        XCTAssertEqual(FeedAlarmPlan.step(for: theirs, armed: armed, now: after(60)), .clear, "the partner took over after it was armed")
        XCTAssertEqual(FeedAlarmPlan.step(for: need(), armed: .init(feed: feed), now: after(60)), .arm(due), "and handed back")
    }

    func testQuietCountsWhenItWouldRing() {
        XCTAssertEqual(FeedAlarmPlan.step(for: need(), armed: armed, now: after(1), isQuiet: { $0 == self.due }), .clear)
        XCTAssertEqual(FeedAlarmPlan.step(for: need(), armed: armed, now: after(1), isQuiet: { $0 <= self.after(60) }), .keep,
                       "quiet for an hour now says nothing about an alarm due in three")
        XCTAssertEqual(FeedAlarmPlan.step(for: need(), armed: .init(feed: feed), now: after(30)), .arm(due), "quiet ended early")
    }

    func testStoppedStaysStoppedUntilTheNextFeed() {
        let stopped = FeedAlarmPlan.Armed(feed: feed, ringsAt: due, isScheduled: false, isDismissed: true)
        let slid = need { $0.due = self.after(200) }
        XCTAssertEqual(FeedAlarmPlan.step(for: slid, armed: stopped, now: after(182)), .keep, "a new prediction for the same feed doesn't ring again")
        XCTAssertEqual(FeedAlarmPlan.step(for: slid, armed: stopped, now: after(182), settingsChanged: true), .arm(after(200)), "a longer gap does")
        let next = need { $0.feed = self.after(190); $0.due = self.after(370) }
        XCTAssertEqual(FeedAlarmPlan.step(for: next, armed: stopped, now: after(191)), .arm(after(370)))
    }

    func testSnoozeSurvivesARefreshButNotQuietOrAHandover() {
        let snoozing = after(185)
        XCTAssertEqual(FeedAlarmPlan.step(for: need(), armed: armed, now: snoozing), .keep)
        XCTAssertEqual(FeedAlarmPlan.step(for: need { $0.due = self.after(200) }, armed: armed, now: snoozing), .keep, "even as the prediction moves")
        XCTAssertEqual(FeedAlarmPlan.step(for: need(), armed: armed, now: snoozing, isQuiet: { $0 < self.after(240) }), .clear, "paused by hand")
        XCTAssertEqual(FeedAlarmPlan.step(for: need(), armed: armed, now: snoozing, isQuiet: { $0 >= snoozing }), .keep, "Quiet hours began after it rang")
        XCTAssertEqual(FeedAlarmPlan.step(for: need { $0.onDutyThen = false }, armed: armed, now: snoozing), .clear)
        XCTAssertEqual(FeedAlarmPlan.step(for: need { $0.feed = snoozing; $0.due = self.after(365) }, armed: armed, now: snoozing), .arm(after(365)))
    }

    func testAPredictionThatSlidIntoThePastKeepsTheAlarm() {
        let now = after(170)
        XCTAssertEqual(FeedAlarmPlan.step(for: need { $0.due = self.after(165) }, armed: armed, now: now), .keep)
        XCTAssertEqual(FeedAlarmPlan.step(for: need { $0.due = self.after(175) }, armed: armed, now: now), .arm(after(175)))
        XCTAssertEqual(FeedAlarmPlan.step(for: need { $0.due = self.after(120) }, armed: armed, now: now, settingsChanged: true), .clear,
                       "a shorter gap picked by hand replaces the old one")
    }

    func testAnAlarmTheSystemLostIsArmedAgain() {
        let restored = FeedAlarmPlan.Armed(feed: feed, ringsAt: due, isScheduled: false)
        XCTAssertEqual(FeedAlarmPlan.step(for: need(), armed: restored, now: after(60)), .arm(due))
        XCTAssertEqual(FeedAlarmPlan.step(for: need(), armed: restored, now: after(181)), .clear, "one that already rang does not come back")
    }

    func testAFeedStartedBeforeTheAlarmWasStoppedStillAnswersIt() {
        let stopped = after(181)
        XCTAssertFalse(FeedAlarmPlan.answers(feed: feed, dismissedAt: stopped, armedFor: feed), "the feed it was armed for")
        XCTAssertTrue(FeedAlarmPlan.answers(feed: after(178), dismissedAt: stopped, armedFor: feed), "nursing began, then the alarm was stopped")
        XCTAssertFalse(FeedAlarmPlan.answers(feed: after(-60), dismissedAt: stopped, armedFor: feed))
        XCTAssertFalse(FeedAlarmPlan.answers(feed: nil, dismissedAt: stopped, armedFor: feed))
        XCTAssertFalse(FeedAlarmPlan.answers(feed: after(178), dismissedAt: stopped, armedFor: nil))
    }
}
