import XCTest
@testable import Mina

/// The one Save at the bottom of every sheet says what it saves.
final class SaveButtonTests: XCTestCase {
    func testItSaysWhatItSaves() {
        XCTAssertEqual([EntryKind.bottle, .nursing, .note].map(\.saveTitle), ["Save bottle", "Save nursing", "Save note"], "as before")
        XCTAssertEqual(EntryKind.extras.filter { $0 != .bath }.map(\.saveTitle),
                       ["Save pumping", "Save milk stash", "Save solid food", "Save growth", "Save medicine", "Save tummy time", "Save temperature"], "bath logs on a tap")
    }

    /// "Tap Save" to Voice Control was enough while that was all it said.
    func testSaveAloneIsAName() {
        XCTAssertEqual(Spoken.names(ofSave: "Save temperature"), ["Save temperature", "Save"])
        XCTAssertEqual(Spoken.names(ofSave: "Adding photo…"), ["Adding photo…", "Save"])
    }
}
