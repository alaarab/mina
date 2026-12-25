import CoreData
import XCTest
@testable import Mina

/// Every launch took the 300 newest entries out of the phone's search and put the
/// same ones back. While iOS was busy the first half took half a minute, or never
/// ended, and until then nothing of hers was found.
@MainActor
final class SearchNoteTests: XCTestCase {
    private let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var note: SearchNote { SearchNote(file: file) }   // each launch makes its own
    private let logbook = Logbook(persistence: PersistenceController(inMemory: true))
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() async throws { Prefs.selectedBabyID = nil }
    override func tearDown() async throws {
        Prefs.selectedBabyID = nil
        note.forget()
    }

    private func found() async throws -> [LogEntryEntity] {
        let entities = await LogEntryEntity.forSearch(in: logbook)
        return try XCTUnwrap(entities)
    }

    func testALaunchWithNothingNewLeavesSearchAlone() async throws {
        let baby = try logbook.createBaby(name: "Olivia", birthDate: .now, in: context)
        try logbook.add(EntryDraft(kind: .sleep, startedAt: .now.addingTimeInterval(-3600)), to: baby, in: context)
        let first = try await found()
        XCTAssertFalse(note.says(first), "nothing was ever put in")
        note.keep(first)
        let second = try await found()
        XCTAssertTrue(note.says(second))
        note.forget()
        XCTAssertFalse(note.says(second), "Mina was ended while it was being put in")
    }

    func testWhateverIsChangedGoesIntoSearch() async throws {
        let baby = try logbook.createBaby(name: "Olivia", birthDate: .now, in: context)
        var draft = EntryDraft(kind: .note, startedAt: .now.addingTimeInterval(-600))
        draft.note = "First smile"
        draft.photo = EntryPhoto(full: Data([1, 2, 3]), thumb: Data([1, 2]))
        let entry = try logbook.add(draft, to: baby, in: context)
        var last = try await found()
        func check(_ what: String, _ change: () throws -> Void) async throws {
            note.keep(last)
            try change()
            last = try await found()
            XCTAssertFalse(note.says(last), what)
        }
        try await check("her note") { entry.note = "First laugh"; try context.save() }
        try await check("when it was") { entry.startedAt = .now.addingTimeInterval(-7200); try context.save() }
        try await check("another picture") { entry.photoThumb = Data([1, 3]); try context.save() }
        try await check("no picture") { entry.photoThumb = nil; try context.save() }
        try await check("one more") { try logbook.add(EntryDraft(kind: .diaper), to: baby, in: context) }
        try await check("a twin, so whose it is") { try logbook.createBaby(name: "Emma", birthDate: .now, in: context); Prefs.selectedBabyID = baby.id }
        try await check("one less") { try logbook.delete(entry, in: context) }
        try await check("the log is gone") { try context.fetch(Baby.request()).forEach(context.delete); try context.save() }
    }

    /// iOS can lose its index without a word, and a new version may put more in it.
    func testAllOfItGoesInAgainAfterADayOrAnUpdate() async throws {
        let baby = try logbook.createBaby(name: "Olivia", birthDate: .now, in: context)
        try logbook.add(EntryDraft(kind: .diaper), to: baby, in: context)
        let entries = try await found()
        note.keep(entries)
        XCTAssertTrue(note.says(entries, now: .now.addingTimeInterval(23 * 3600)))
        XCTAssertFalse(note.says(entries, now: .now.addingTimeInterval(25 * 3600)))
        XCTAssertFalse(note.says(entries, now: .now.addingTimeInterval(-3600)), "the clock was set back")
        XCTAssertFalse(SearchNote(file: file, version: "next").says(entries))
    }
}
