import CoreData
import XCTest
@testable import Mina

/// The partner updated first, and logs things this version has no name for.
/// It shows them as best it can and must not rewrite them.
final class NewerVersionEntryTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        baby = try logbook.createBaby(name: "Test", birthDate: start, in: context)
    }
    override func tearDown() { Prefs.lastNursingSide = nil }

    private func entry(_ kind: String, side: String? = nil, diaper: String? = nil) throws -> LogEntry {
        let entry = try logbook.add(EntryDraft(kind: .note, startedAt: start), to: baby, in: context)
        (entry.kindRaw, entry.sideRaw, entry.diaperRaw) = (kind, side, diaper)
        entry.label = "Pool"
        try context.save()
        return entry
    }

    private func raw(_ entry: LogEntry) -> [String?] { [entry.kindRaw, entry.sideRaw, entry.diaperRaw, entry.label] }

    func testEditingTheNoteKeepsTheRest() throws {
        for (kind, side, diaper) in [("swimming", "left", nil), ("diaper", nil, "blowout"), ("nursing", "bottleAndLeft", nil)] as [(String, String?, String?)] {
            let entry = try entry(kind, side: side, diaper: diaper)
            var edit = EntryDraft(entry: entry)
            edit.note = "Loved it"
            try logbook.update(entry, to: edit, in: context)
            XCTAssertEqual(entry.note, "Loved it")
            XCTAssertEqual(raw(entry), [kind, side, diaper, "Pool"])
        }
    }

    func testUndoingADeleteKeepsThemAll() throws {
        for (kind, side, diaper) in [("swimming", "left", nil), ("diaper", nil, "blowout")] as [(String, String?, String?)] {
            let entry = try entry(kind, side: side, diaper: diaper)
            let deleted = DeletedEntry(entry)
            try logbook.delete(entry, in: context)
            XCTAssertEqual(raw(try logbook.restore(deleted, to: baby, in: context)), [kind, side, diaper, "Pool"])
        }
    }

    /// Picking a value this version does know still replaces it.
    func testAChoiceTheParentMadeIsSaved() throws {
        let entry = try entry("diaper", diaper: "blowout")
        var edit = EntryDraft(entry: entry)
        edit.diaper = .dirty
        try logbook.update(entry, to: edit, in: context)
        XCTAssertEqual(entry.diaperRaw, "dirty")
    }

    /// The values that don't belong to a kind are still left out of it.
    func testASideOnABottleIsNotKept() throws {
        var draft = EntryDraft(kind: .bottle, startedAt: start)
        draft.side = .left
        draft.diaper = .wet
        let entry = try logbook.add(draft, to: baby, in: context)
        XCTAssertEqual(raw(entry), ["bottle", nil, nil, nil])
        draft.kind = .nursing
        logbook.apply(draft, to: entry)
        XCTAssertEqual(raw(entry), ["nursing", "left", nil, nil])
        draft.kind = .note
        logbook.apply(draft, to: entry)
        XCTAssertEqual(raw(entry), ["note", nil, nil, nil])
    }
}
