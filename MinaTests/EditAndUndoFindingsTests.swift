import CoreData
import XCTest
@testable import Mina

/// Two phones, one entry: ways the editor and Undo still change what they shouldn't.
final class EditAndUndoFindingsTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        baby = try logbook.createBaby(name: "Test", birthDate: start, in: context)
    }
    override func tearDown() { Prefs.lastNursingSide = nil; Prefs.defaults.removeObject(forKey: "nursingFinishes") }

    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    /// The partner taps Done by mistake. This phone opens the entry to add a
    /// note, the partner taps Undo, and then the note is saved. The editor
    /// passes `stopNursingAt` for every session it shows as finished.
    func testANoteDoesNotStopATimerThePartnerSetRunningAgain() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        var stopped = StoppedTimers(.nursing, for: baby, in: context)
        try logbook.endNursing(entry, at: at(5), in: context)
        stopped.noteEnds()
        let opened = EntryDraft(entry: entry)
        try logbook.resume(stopped, for: baby, in: context)
        var edited = opened
        edited.note = "Sleepy"
        try logbook.update(entry, from: opened, to: edited, stopNursingAt: at(5), in: context)
        XCTAssertEqual(entry.note, "Sleepy")
        XCTAssertNil(entry.endedAt, "still nursing: only a note was added")
    }

    /// The same, but the length or the side was corrected here.
    func testWhatIsCorrectedOnATimerSetRunningAgain() throws {
        for corrects in ["length", "side"] {
            let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
            var stopped = StoppedTimers(.nursing, for: baby, in: context)
            try logbook.endNursing(entry, at: at(5), in: context)
            stopped.noteEnds()
            let opened = EntryDraft(entry: entry)
            try logbook.resume(stopped, for: baby, in: context)
            var edited = opened
            edited.label = ""
            if corrects == "side" { edited.side = .right } else { edited.endedAt = at(12) }
            try logbook.update(entry, from: opened, to: edited, stopNursingAt: edited.endedAt, in: context)
            if corrects == "side" {
                XCTAssertTrue(entry.isOngoingNursing)
                XCTAssertEqual(Logbook.sideLog(of: entry).map(\.side), [.right], "still a timer, on the other side")
                try logbook.endNursing(entry, at: at(20), in: context)
                XCTAssertEqual(entry.label, "right 20m")
            } else {
                XCTAssertEqual(entry.endedAt, at(12))
                XCTAssertNil(entry.label)
            }
            try logbook.delete(entry, in: context)
        }
    }

    /// Stopping a timer in the editor without touching its start. The editor
    /// reads the clock twice, so `start` comes out a few microseconds early,
    /// counts as corrected, and replaces the start the partner corrected.
    func testStoppingInTheEditorKeepsAStartThePartnerCorrected() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        let opened = EntryDraft(entry: entry)
        entry.startedAt = at(-10)
        entry.label = EntryInput.sideLog(entry.label ?? "", start: at(-10), side: nil)
        try context.save()
        // `EntryEditor.init`: `latest` first, `length` a moment later.
        let latest = at(20), length = at(20).addingTimeInterval(0.000005).timeIntervalSince(start)
        var edited = opened
        edited.startedAt = EntryInput.finishedStart(opened.startedAt, length: length, now: latest)
        try logbook.update(entry, from: opened, to: edited, stopNursingAt: edited.startedAt.addingTimeInterval(length), in: context)
        XCTAssertEqual(try XCTUnwrap(entry.startedAt).timeIntervalSince(at(-10)), 0, accuracy: 1)
    }

    /// Left was tapped for right. While that is corrected here, the partner
    /// switches sides and stops. A timer still running keeps both.
    func testCorrectingTheFirstSideKeepsBothOnceThePartnerSwitchedAndStopped() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        let opened = EntryDraft(entry: entry)
        try logbook.switchNursingSide(entry, at: at(8), in: context)
        try logbook.endNursing(entry, at: at(14), in: context)
        var edited = opened
        edited.side = .right
        try logbook.update(entry, from: opened, to: edited, in: context)
        XCTAssertEqual(entry.endedAt, at(14))
        XCTAssertEqual(entry.side, .both, "she nursed on both")
    }

    /// The partner corrects the side in the seconds before Undo is tapped here.
    func testUndoingDoneKeepsASideThePartnerCorrected() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        var stopped = StoppedTimers(.nursing, for: baby, in: context)
        try logbook.endNursing(entry, at: at(5), in: context)
        stopped.noteEnds()
        var edited = EntryDraft(entry: entry)
        edited.side = .right
        edited.label = ""
        try logbook.update(entry, to: edited, in: context)
        do { try logbook.resume(stopped, for: baby, in: context) } catch is UndoRefusal {}
        XCTAssertEqual(entry.side, .right)
    }

    /// 1.1.1 always wrote "left · right", so the last one isn't where she finished.
    func testASplitFrom111DoesNotSayWhereSheFinished() throws {
        let entry = try logbook.startNursing(side: .right, for: baby, at: start, in: context)
        Prefs.lastNursingSide = nil
        // Right for 6 minutes, then left for 9, as the partner's 1.1.1 saves it.
        entry.side = .both
        entry.endedAt = at(15)
        entry.label = "left 9m · right 6m"
        entry.deviceID = "partner"
        try context.save()
        logbook.didChangeEntries(for: baby, in: context, feedChanged: false)
        XCTAssertNotEqual(Prefs.lastNursingSide, .right, "she finished on the left")
    }

    // MARK: Attacks that found nothing, to be sure of it

    func testANoteOnASleepThePartnerReopenedLeavesHerAsleep() throws {
        let entry = try logbook.add(EntryDraft(kind: .sleep, startedAt: start), to: baby, in: context)
        var stopped = StoppedTimers(.sleep, for: baby, in: context)
        try logbook.endSleep(for: baby, at: at(40), in: context)
        stopped.noteEnds()
        let opened = EntryDraft(entry: entry)
        try logbook.resume(stopped, for: baby, in: context)
        var edited = opened
        edited.note = "Rocked"
        try logbook.update(entry, from: opened, to: edited, stopNursingAt: at(40), in: context)
        XCTAssertNil(entry.endedAt)
    }

    func testValuesOnlyANewerVersionKnowsSurviveANote() throws {
        let entry = try logbook.add(EntryDraft(kind: .diaper, startedAt: start), to: baby, in: context)
        (entry.kindRaw, entry.sideRaw, entry.diaperRaw) = ("swim", "cradle", "blowout")
        try context.save()
        var edited = EntryDraft(entry: entry)
        edited.note = "Fun"
        try logbook.update(entry, to: edited, in: context)
        XCTAssertEqual([entry.kindRaw, entry.sideRaw, entry.diaperRaw, entry.note], ["swim", "cradle", "blowout", "Fun"])
    }

    func testUndoAfterThePartnerDeletedTheStoppedTimer() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        var stopped = StoppedTimers(.nursing, for: baby, in: context)
        try logbook.endNursing(entry, at: at(5), in: context)
        stopped.noteEnds()
        try logbook.delete(entry, in: context)
        try logbook.resume(stopped, for: baby, in: context)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 0)
    }

    func testUndoWhenBothPhonesStoppedTheTimer() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        var stopped = StoppedTimers(.nursing, for: baby, in: context)
        try logbook.endNursing(entry, at: at(5), in: context)
        stopped.noteEnds()
        entry.endedAt = at(9)
        try context.save()
        XCTAssertThrowsError(try logbook.resume(stopped, for: baby, in: context))
        XCTAssertEqual(entry.endedAt, at(9))
    }
}
