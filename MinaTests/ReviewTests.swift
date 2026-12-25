import CoreData
import XCTest
@testable import Mina

final class ReviewTests: XCTestCase {
    func testEditingANotePreservesRemoteWakeAndRejectsConflictingNotes() throws {
        let sleep = try book.add(EntryDraft(kind: .sleep), to: baby, in: context)
        let original = EntryDraft(entry: sleep)
        var edit = original
        edit.note = "Quiet"
        let wake = original.startedAt.addingTimeInterval(600)
        try book.endSleep(for: baby, at: wake, in: context)
        try book.applyEdits(edit, original: original, to: sleep)
        XCTAssertEqual(sleep.endedAt, wake)
        XCTAssertEqual(sleep.note, "Quiet")
        sleep.note = "Changed"
        edit.startedAt = original.startedAt.addingTimeInterval(60)
        XCTAssertThrowsError(try book.applyEdits(edit, original: original, to: sleep))
        XCTAssertEqual(sleep.note, "Changed")
        XCTAssertEqual(sleep.startedAt, original.startedAt)
    }

    func testMergeIncludesUndatedEntriesAndAbortsWithoutDeletingOnFailure() throws {
        let target = try book.createBaby(name: "Test", birthDate: .now, in: context)
        let entry = try book.add(EntryDraft(kind: .note), to: baby, in: context)
        entry.startedAt = nil
        try context.save()
        let sourceID = baby.objectID
        let id = entry.id
        XCTAssertThrowsError(try Logbook.isolatedWrite(in: context) { writer in
            writer.delete(try writer.existingObject(with: sourceID))
            throw CocoaError(.fileReadUnknown)
        } as Void)
        XCTAssertFalse(context.hasChanges)
        XCTAssertEqual(try context.fetch(Baby.request()).count, 2)
        XCTAssertEqual(try book.merge(baby, into: target, in: context), 1)
        let moved = try XCTUnwrap(context.fetch(LogEntry.request()).first)
        XCTAssertEqual(moved.baby, target)
        XCTAssertEqual(moved.id, id)
        XCTAssertNil(moved.startedAt)
    }

    private var book: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!

    override func setUpWithError() throws {
        book = Logbook(persistence: PersistenceController(inMemory: true))
        context = book.persistence.container.viewContext
        baby = try book.createBaby(name: "Test", birthDate: .now, in: context)
    }

    func testConfirmationKeepsTheOriginalShareAndRejectsMissingOrRenamedLogs() throws {
        let target = try book.createBaby(name: "Test", birthDate: .now, in: context)
        let prompt = MergeCandidate(local: baby, shared: target)
        let earlier = try book.createBaby(name: "A", birthDate: .now, in: context)
        let shared = { (child: Baby) in child == target || child == earlier }
        let all = try context.fetch(Baby.request())
        XCTAssertEqual(prompt.resolve(in: all, isShared: shared)?.shared, target)
        XCTAssertNil(prompt.resolve(in: [earlier, baby], isShared: shared))
        XCTAssertNil(prompt.resolve(in: all, isShared: { _ in false }))
        target.name = "Other"
        XCTAssertNil(prompt.resolve(in: all, isShared: shared))
    }
}
