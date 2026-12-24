import CoreData
import XCTest
@testable import Mina

/// Undo on Today has to give back exactly what the tap took away.
final class UndoTests: XCTestCase {
    private var persistence: PersistenceController!
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = persistence.container.viewContext
        baby = try logbook.createBaby(name: "Test", birthDate: start, in: context)
    }

    func testRestoringADeletedEntryKeepsItsIdentity() throws {
        var draft = EntryDraft(kind: .bottle, startedAt: start)
        draft.amountML = 120
        draft.note = "Spit up"
        draft.loggedBy = "Mom"
        let entry = try logbook.add(draft, to: baby, in: context)
        entry.deviceID = "her phone"
        entry.createdAt = start.addingTimeInterval(60)
        try context.save()
        let id = try XCTUnwrap(entry.id)

        let deleted = DeletedEntry(entry)
        try logbook.delete(entry, in: context)
        XCTAssertNil(logbook.lastFeed(for: baby, in: context))

        try logbook.restore(deleted, to: baby, in: context)
        let restored = try XCTUnwrap(logbook.lastFeed(for: baby, in: context))
        XCTAssertEqual(restored.id, id)
        XCTAssertEqual(restored.startedAt, start)
        XCTAssertEqual(restored.createdAt, start.addingTimeInterval(60))
        XCTAssertEqual(restored.deviceID, "her phone", "still her partner's entry")
        XCTAssertEqual(restored.amountML, 120)
        XCTAssertEqual(restored.note, "Spit up")
        XCTAssertEqual(restored.loggedBy, "Mom")
        XCTAssertFalse(context.hasChanges)
    }

    func testRevertingAStoppedNursingTimerSetsItRunningAgain() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        try logbook.switchNursingSide(entry, at: start.addingTimeInterval(480), in: context)
        let running = EntryDraft(entry: entry)
        try logbook.endNursing(entry, at: start.addingTimeInterval(500), in: context)
        XCTAssertFalse(entry.isOngoingNursing)

        try logbook.revert(entry, to: running, in: context)
        XCTAssertTrue(entry.isOngoingNursing)
        XCTAssertEqual(logbook.ongoingNursing(for: baby, in: context), entry)
        try logbook.endNursing(entry, at: start.addingTimeInterval(840), in: context)
        XCTAssertEqual(entry.label, "left 8m · right 6m", "the split picks up where it left off")
    }

    func testRevertingWokeUpPutsHerBackToSleep() throws {
        try logbook.add(EntryDraft(kind: .sleep, startedAt: start), to: baby, in: context)
        let sleep = try XCTUnwrap(logbook.ongoingSleep(for: baby, in: context))
        let asleep = EntryDraft(entry: sleep)
        try logbook.endSleep(for: baby, at: start.addingTimeInterval(60), in: context)
        try logbook.revert(sleep, to: asleep, in: context)
        XCTAssertEqual(logbook.ongoingSleep(for: baby, in: context), sleep)
        XCTAssertEqual(sleep.startedAt, start)
    }

    // MARK: When the save fails

    private struct DiskFull: Error {}
    private final class FlakyContext: NSManagedObjectContext {
        var failing = false
        override func save() throws {
            if failing { throw DiskFull() }
            try super.save()
        }
    }

    /// The same log through a context whose saves can be made to fail.
    private func flaky() throws -> (context: FlakyContext, baby: Baby) {
        let context = FlakyContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = persistence.container.persistentStoreCoordinator
        return (context, try logbook.createBaby(name: "Test", birthDate: start, in: context))
    }

    func testAFailedEditLeavesTheEntryAsItWas() throws {
        let (context, baby) = try flaky()
        var bottle = EntryDraft(kind: .bottle, startedAt: start)
        bottle.amountML = 120
        let entry = try logbook.add(bottle, to: baby, in: context)
        bottle.amountML = 60
        context.failing = true
        XCTAssertThrowsError(try logbook.update(entry, to: bottle, in: context))
        XCTAssertEqual(entry.amountML, 120)
        XCTAssertFalse(context.hasChanges, "the next save must not carry the failed edit")
        context.failing = false
        try logbook.update(entry, to: bottle, in: context)
        XCTAssertEqual(entry.amountML, 60)
    }

    func testAFailedStopInTheEditorKeepsTheTimerRunning() throws {
        let (context, baby) = try flaky()
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        var edit = EntryDraft(entry: entry)
        edit.note = "Sleepy"
        context.failing = true
        XCTAssertThrowsError(try logbook.update(entry, to: edit, stopNursingAt: start.addingTimeInterval(600), in: context))
        XCTAssertTrue(entry.isOngoingNursing)
        XCTAssertNil(entry.note)
        XCTAssertFalse(context.hasChanges)
        context.failing = false
        try logbook.update(entry, to: edit, stopNursingAt: start.addingTimeInterval(600), in: context)
        XCTAssertEqual(entry.label, "left 10m")
        XCTAssertEqual(entry.note, "Sleepy")
    }

    func testAFailedUndoOfADeleteCanBeTriedAgain() throws {
        let (context, baby) = try flaky()
        let entry = try logbook.add(EntryDraft(kind: .bath, startedAt: start), to: baby, in: context)
        let deleted = DeletedEntry(entry)
        try logbook.delete(entry, in: context)
        context.failing = true
        XCTAssertThrowsError(try logbook.restore(deleted, to: baby, in: context))
        XCTAssertFalse(context.hasChanges)
        context.failing = false
        try logbook.restore(deleted, to: baby, in: context)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 1)
    }
}
