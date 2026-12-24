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

    // MARK: Deleted by both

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
