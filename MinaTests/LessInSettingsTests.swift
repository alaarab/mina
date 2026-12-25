import XCTest
@testable import Mina

/// The small print of Settings. Two thirds of the first screen was it, and most of that
/// said what the row above says, or what only matters once the row is opened.
final class LessInSettingsTests: XCTestCase {
    private func words(_ text: String) -> Int { text.split(whereSeparator: \.isWhitespace).count }

    func testUnderARowIsOnlyWhatTheRowDoesntSay() {
        for many in [false, true] {
            for others in [false, true] {
                let notes = [SettingsNotes.notifications(hasAlarm: true), SettingsNotes.notifications(hasAlarm: false), SettingsNotes.whoIsOn(hasManyPhones: many), SettingsNotes.quiet,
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

    /// Xcode gave up on this text while it was put together inside the view.
    func testUnderTheScheduleWhatIsOnlySometimesThereComesFirst() {
        let always = SettingsNotes.schedule(name: "Mina", hasOthers: false, hasManyPhones: false, first: [nil, nil])
        XCTAssertTrue(always.hasPrefix("A shift can cross midnight."), always)
        XCTAssertTrue(always.hasSuffix("goes to both phones."), always)
        let all = SettingsNotes.schedule(name: "Mina", hasOthers: true, hasManyPhones: true, first: ["Sharing ended.", "It is 9:00 PM there."])
        XCTAssertTrue(all.hasPrefix("Sharing ended.\n\nIt is 9:00 PM there.\n\nThese are Mina's shifts, on every phone. "), all)
        XCTAssertTrue(all.hasSuffix("goes to every phone."), all)
    }
}
