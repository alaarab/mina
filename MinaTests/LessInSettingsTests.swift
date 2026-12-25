import XCTest
@testable import Mina

/// The small print of Settings. Two thirds of the first screen was it, and most of that
/// said what the row above says, or what only matters once the row is opened.
final class LessInSettingsTests: XCTestCase {
    private func words(_ text: String) -> Int { text.split(whereSeparator: \.isWhitespace).count }

    func testUnderARowIsOnlyWhatTheRowDoesntSay() {
        for many in [false, true] {
            for others in [false, true] {
                let notes = [SettingsNotes.notifications(hasAlarm: true), SettingsNotes.notifications(hasAlarm: false), SettingsNotes.whoIsOn(hasManyPhones: many), SettingsNotes.quiet(hasManyPhones: many),
                             SettingsNotes.display(hours: "10 PM to 6 AM", hasOthers: others), SettingsNotes.siri(example: "4 ounces", hasControls: others)]
                for note in notes { XCTAssertLessThanOrEqual(words(note), 50, note) }
                XCTAssertLessThanOrEqual(words(SettingsNotes.backups(hasOthers: others)), 70)
            }
        }
    }

    /// What decides whether the alarm can be relied on stays on the first screen.
    func testWhatAParentCountsOnAtNightIsStillThere() {
        for hasAlarm in [false, true] {
            let note = SettingsNotes.notifications(hasAlarm: hasAlarm)
            XCTAssertTrue(note.contains("silent mode or a Focus keeps it quiet"), note)
            XCTAssertEqual(note.contains("rings through a Focus too"), hasAlarm)
            XCTAssertEqual(note.contains("Stopping it logs nothing; Today asks whether she ate."), hasAlarm)
            XCTAssertEqual(note.contains("needs iOS 26"), !hasAlarm)
        }
        XCTAssertTrue(SettingsNotes.whoIsOn(hasManyPhones: false).hasSuffix("With nobody on, both do."))
        XCTAssertTrue(SettingsNotes.whoIsOn(hasManyPhones: true).hasSuffix("With nobody on, every phone does both."))
        XCTAssertTrue(SettingsNotes.backups(hasOthers: false).contains("They are only on this phone"))
        XCTAssertTrue(SettingsNotes.display(hours: "22:00 to 6:00", hasOthers: false).hasPrefix("Dim mode uses Mina's dark colors from 22:00 to 6:00;"))
    }

    /// The backup alarm was explained under a row that says "Shifts: Off".
    func testTheRestIsOneTapAwayUnderShifts() {
        for many in [false, true] {
            let first = SettingsNotes.whoIsOn(hasManyPhones: many), inside = SettingsNotes.shifts(hasManyPhones: many)
            for words in ["“I'm on”", "30 minutes overdue", "a backup alarm", "turn its feed alarm and reminder off", "Charge the one that's on."] {
                XCTAssertTrue(inside.contains(words), words)
                XCTAssertFalse(first.contains(words), words)
            }
        }
    }
}
