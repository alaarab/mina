import Foundation
import XCTest
#if MINA_ENTRY_INPUT
@testable import MinaEntryInput
#else
@testable import Mina
#endif

final class EntryInputTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Times

    func testAFinishedSessionCountsBackFromNow() {
        XCTAssertEqual(EntryInput.finishedStart(nil, length: 15 * 60, now: now), now.addingTimeInterval(-15 * 60))
    }

    func testAFinishedSessionCannotEndInTheFuture() {
        let fiveMinutesAgo = now.addingTimeInterval(-5 * 60)
        XCTAssertEqual(EntryInput.finishedStart(fiveMinutesAgo, length: 15 * 60, now: now), now.addingTimeInterval(-15 * 60))
        XCTAssertEqual(EntryInput.finishedStart(now.addingTimeInterval(600), length: 0, now: now), now)
    }

    func testAnEarlierStartIsLeftAlone() {
        let anHourAgo = now.addingTimeInterval(-3600)
        XCTAssertEqual(EntryInput.finishedStart(anHourAgo, length: 15 * 60, now: now), anHourAgo)
    }

    func testSideLogFollowsACorrectedStartAndSide() {
        let start = Date(timeIntervalSince1970: 700)
        XCTAssertEqual(EntryInput.sideLog("left:1000", start: start, side: nil), "left:700")
        XCTAssertEqual(EntryInput.sideLog("left:1000", start: start, side: "right"), "right:700")
        XCTAssertEqual(EntryInput.sideLog("left:1000|right:1600", start: start, side: nil), "left:700|right:1600")
        XCTAssertEqual(EntryInput.sideLog("", start: start, side: "right"), "", "a timer with no side log keeps none")
    }
}
