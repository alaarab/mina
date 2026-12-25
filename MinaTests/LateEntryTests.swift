import XCTest
@testable import Mina

/// What is logged 40 minutes late, with taps on "-30m" and not the wheels of the date picker.
final class LateEntryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    func testThreeTapsAreFortyMinutes() {
        XCTAssertEqual([-30, -5, -5].reduce(now) { EntryInput.moved($0, by: $1, in: .distantPast ... now) }, ago(40))
    }

    /// A tap too many the other way is now, and not in ten minutes.
    func testATimeStaysWithinWhatItCanBe() {
        XCTAssertEqual(EntryInput.moved(ago(5), by: 15, in: .distantPast ... now), now)
        XCTAssertEqual(EntryInput.moved(ago(5), by: -15, in: ago(10) ... now), ago(10), "she can't wake up before she fell asleep")
    }

    /// "+5m" on a time that is now would be a button that does nothing.
    func testAButtonThatWouldDoNothingIsOff() {
        let past = Date.distantPast ... now
        XCTAssertTrue(EntryInput.canMove(now, by: -30, in: past))
        XCTAssertFalse(EntryInput.canMove(now, by: 5, in: past))
        XCTAssertFalse(EntryInput.canMove(ago(0.5), by: 5, in: past), "the sheet has been open for half a minute")
        XCTAssertTrue(EntryInput.canMove(ago(2), by: 5, in: past))
        XCTAssertFalse(EntryInput.canMove(ago(10), by: -5, in: ago(10) ... now))
        XCTAssertFalse(EntryInput.canMove(now.addingTimeInterval(60), by: 5, in: past), "the picker takes one a minute ahead")
    }
}
