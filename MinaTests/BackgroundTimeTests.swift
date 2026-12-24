import XCTest
@testable import Mina

/// Time asked of iOS has to last until the alarm has moved, and be given back.
final class BackgroundTimeTests: XCTestCase {
    func testOneRunCoversWhatBeganBeforeIt() {
        let time = BackgroundTime("Test")
        XCTAssertFalse(time.isHeld)
        time.begin()
        time.begin()
        XCTAssertTrue(time.isHeld)
        time.claim()
        time.end()
        XCTAssertFalse(time.isHeld)
    }

    func testAnEntryThatArrivesDuringARunKeepsItUntilTheNext() {
        let time = BackgroundTime("Test")
        time.begin()
        time.claim()
        time.begin()   // the follow-up for this one is still two seconds off
        time.end()
        XCTAssertTrue(time.isHeld)
        time.claim()
        time.end()
        XCTAssertFalse(time.isHeld)
    }

    func testRunsThatOverlapHoldItTogether() {
        let time = BackgroundTime("Test")
        for _ in 0..<2 { time.begin(); time.claim() }
        time.end()
        XCTAssertTrue(time.isHeld)
        time.end()
        XCTAssertFalse(time.isHeld)
    }
}
