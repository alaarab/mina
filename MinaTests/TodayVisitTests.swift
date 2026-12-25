import XCTest
@testable import Mina

/// One question at a time. The phone that joins a log at 3 AM has two to ask.
@MainActor
final class TodayVisitTests: XCTestCase {
    func testTheNameWaitsForTheNextVisitWhenNotificationsAreAsked() async throws {
        let visit = TodayVisit()
        XCTAssertFalse(visit.hasRoom, "not before it's clear what else there is to ask")
        visit.asksAboutNotifications()
        XCTAssertFalse(visit.hasRoom)
        // The answer to iOS makes Mina active again, with nothing left to ask.
        visit.asksNothing()
        XCTAssertFalse(visit.hasRoom, "still the same visit")
        visit.ended()
        XCTAssertFalse(visit.hasRoom)
        visit.asksNothing()
        XCTAssertTrue(visit.hasRoom)
    }

    func testWithNothingElseToAskTheCardIsThereAtOnceAndStays() async throws {
        let visit = TodayVisit()
        visit.asksNothing()
        XCTAssertTrue(visit.hasRoom)
        visit.ended()
        XCTAssertTrue(visit.hasRoom, "a name half typed isn't taken off the screen")
    }

    func testAQuestionThatCouldNotComeUpKeepsNothingWaiting() async throws {
        let visit = TodayVisit()
        visit.asksAboutNotifications()
        visit.asksNothing(putOff: true)
        XCTAssertTrue(visit.hasRoom)
    }
}
