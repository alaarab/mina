import CoreData
import XCTest
@testable import Mina

/// The editor as a parent uses it at night: left open on a lap, Save tapped
/// twice, the same entry deleted by the other parent.
final class EditorInterruptedTests: XCTestCase {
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

    // MARK: Left open

    /// The editor's own steps, for a timer that is switched off at `now`.
    private func stop(_ entry: LogEntry, openedAt: Date, now: Date, movingStartTo moved: Date? = nil) throws {
        let (opened, isRunning) = EntryDraft.opening(entry, now: openedAt)
        XCTAssertTrue(isRunning)
        let latest = EntryInput.latest(openedAt, now: now)
        let ongoing = EntryInput.finishedStart(moved ?? opened.startedAt, length: 0, now: latest)
        let length = EntryInput.session(from: ongoing, to: now).length
        var edited = opened
        edited.startedAt = EntryInput.finishedStart(moved ?? opened.startedAt, length: length, now: latest)
        try logbook.update(entry, from: opened, to: edited, stopNursingAt: edited.startedAt.addingTimeInterval(length), in: context)
    }

    /// Opened ten minutes in, put down, and switched off when she's done: it
    /// ended at ten minutes, and stepping it up to thirty moved the start back.
    func testATimerIsStoppedNowAndNotWhenTheEditorWasOpened() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        try stop(entry, openedAt: at(10), now: at(30))
        XCTAssertEqual([entry.startedAt, entry.endedAt], [start, at(30)])
        XCTAssertEqual(entry.label, "left 30m")
    }

    /// She latched ten minutes after the timer was started. The minutes were
    /// still those of the old start, and pushed the new one back to it.
    func testAStartCorrectedBeforeStoppingStays() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        try stop(entry, openedAt: at(20), now: at(21), movingStartTo: at(10))
        XCTAssertEqual([entry.startedAt, entry.endedAt], [at(10), at(21)])
        XCTAssertEqual(entry.label, "left 11m")
    }

    /// The other phone's clock can be a little ahead.
    func testNothingMovesPastNowOrWhereItWas() {
        XCTAssertEqual(EntryInput.latest(at(10), now: at(30)), at(30))
        XCTAssertEqual(EntryInput.latest(at(10), now: at(9)), at(10))
        XCTAssertEqual(EntryInput.session(from: start, to: at(8.4)).minutes, 8)
        XCTAssertEqual(EntryInput.session(from: start, to: start).minutes, 1)
        XCTAssertEqual(EntryInput.session(from: at(1), to: start).length, 0)
    }

    // MARK: Save, tapped twice

    /// The editor is still on screen while it closes, so the second tap of a
    /// double tap saves the same edit again.
    func testSavingAStoppedTimerTwiceKeepsItsSplit() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        try logbook.switchNursingSide(entry, at: at(8), in: context)
        let opened = EntryDraft(entry: entry)
        for _ in 1...2 {
            try logbook.update(entry, from: opened, to: opened, stopNursingAt: at(14), in: context)
            XCTAssertEqual(entry.endedAt, at(14))
            XCTAssertEqual(entry.label, "left 8m · right 6m")
        }
    }

    func testSoDoesOneWithItsStartCorrected() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        try logbook.switchNursingSide(entry, at: at(8), in: context)
        let opened = EntryDraft(entry: entry)
        var edited = opened
        edited.startedAt = at(-2)
        for _ in 1...2 {
            try logbook.update(entry, from: opened, to: edited, stopNursingAt: at(14), in: context)
            XCTAssertEqual([entry.startedAt, entry.endedAt], [at(-2), at(14)])
            XCTAssertEqual(entry.label, "left 10m · right 6m")
        }
    }

    // MARK: Deleted by the partner

    /// A sheet stays open as long as its item keeps its id.
    func testTheEditorStaysOpenWhenThePartnerDeletesTheEntry() throws {
        let entry = try logbook.add(EntryDraft(kind: .note, startedAt: start), to: baby, in: context)
        let id = EditedEntry(entry: entry).id
        context.delete(entry)
        try context.save()
        XCTAssertEqual(EditedEntry(entry: entry).id, id)
    }

    /// Both parents see the bottle that is there twice, and both delete it.
    func testAnEntryThePartnerDeletedIsNotDeletedAgain() throws {
        let entry = try logbook.add(EntryDraft(kind: .bottle, startedAt: start), to: baby, in: context)
        let opened = EntryDraft(entry: entry)
        context.delete(entry)   // as iCloud does
        try context.save()

        XCTAssertThrowsError(try logbook.delete(entry, in: context), "or Today offers to undo it, and puts an empty note in the log")
        XCTAssertThrowsError(try logbook.update(entry, from: opened, to: opened, in: context))
        XCTAssertFalse(context.hasChanges)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 0)
    }
}
