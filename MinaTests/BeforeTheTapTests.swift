import XCTest
@testable import Mina

/// "Delete this entry?" asked, and said neither that there is no Undo here, as there is
/// after a swipe, nor that the entry goes from the other parent's phone. "Clear the
/// schedule" didn't ask at all, and took the partner's shifts along.
final class BeforeTheTapTests: XCTestCase {
    func testDeletingInTheEditorSaysWhatGoes() {
        XCTAssertEqual(BeforeTheTap.deleteEntry(hasPhoto: false), "It goes from every phone that has this log. There is no undo.")
        XCTAssertEqual(BeforeTheTap.deleteEntry(hasPhoto: true), "It goes, with its photo, from every phone that has this log. There is no undo.")
    }

    func testClearingTheScheduleSaysThatItIsEverybodys() {
        XCTAssertTrue(BeforeTheTap.clearSchedule.hasPrefix("Everybody's shifts go, on every phone"))
        XCTAssertTrue(BeforeTheTap.clearSchedule.contains("rings on each phone that has it turned on"))
    }
}
