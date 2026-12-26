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

    func testUndoUsesTheEntryAlreadyBackFromABackup() throws {
        let entry = try logbook.add(EntryDraft(kind: .note, startedAt: start), to: baby, in: context)
        let file = try Backup.exportData(baby: baby, in: context)
        let deleted = DeletedEntry(entry)
        try logbook.delete(entry, in: context)
        try Backup.importData(file, into: baby, in: context)
        let back = try XCTUnwrap(logbook.entries(for: baby, from: .distantPast, in: context).first)
        back.note = "Corrected"
        try context.save()

        XCTAssertTrue(try logbook.restore(deleted, to: baby, in: context) === back)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).map(\.note), ["Corrected"])
        let other = try logbook.createBaby(name: "Ada", birthDate: start, in: context)
        XCTAssertEqual(try logbook.restore(deleted, to: other, in: context).baby, other)
    }

    func testRevertingAStoppedNursingTimerSetsItRunningAgain() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        try logbook.switchNursingSide(entry, at: start.addingTimeInterval(480), in: context)
        let stopped = StoppedTimers(.nursing, for: baby, in: context)
        try logbook.endNursing(entry, at: start.addingTimeInterval(500), in: context)
        XCTAssertFalse(entry.isOngoingNursing)

        try logbook.resume(stopped, for: baby, in: context)
        XCTAssertTrue(entry.isOngoingNursing)
        XCTAssertEqual(logbook.ongoingNursing(for: baby, in: context), entry)
        try logbook.endNursing(entry, at: start.addingTimeInterval(840), in: context)
        XCTAssertEqual(entry.label, "left 8m · right 6m", "the split picks up where it left off")
    }

    func testRevertingWokeUpPutsHerBackToSleep() throws {
        try logbook.add(EntryDraft(kind: .sleep, startedAt: start), to: baby, in: context)
        let sleep = try XCTUnwrap(logbook.ongoingSleep(for: baby, in: context))
        let stopped = StoppedTimers(.sleep, for: baby, in: context)
        try logbook.endSleep(for: baby, at: start.addingTimeInterval(60), in: context)
        try logbook.resume(stopped, for: baby, in: context)
        XCTAssertEqual(logbook.ongoingSleep(for: baby, in: context), sleep)
        XCTAssertEqual(sleep.startedAt, start)
    }

    /// "Woke up" also ends the sleep the other phone started. Undo gives both
    /// back: if the second was the mistake, deleting it must leave the first.
    func testRevertingWokeUpReopensTheOtherPhonesSleepToo() throws {
        let mom = try logbook.add(EntryDraft(kind: .sleep, startedAt: start), to: baby, in: context)
        let dad = try logbook.add(EntryDraft(kind: .sleep, startedAt: start.addingTimeInterval(300)), to: baby, in: context)
        let stopped = StoppedTimers(.sleep, for: baby, in: context)
        try logbook.endSleep(for: baby, at: start.addingTimeInterval(600), in: context)
        mom.note = "In the car"
        try context.save()

        try logbook.resume(stopped, for: baby, in: context)
        XCTAssertEqual([mom, dad].map(\.endedAt), [nil, nil])
        XCTAssertEqual(mom.note, "In the car", "written since, so not undone")
        try logbook.delete(dad, in: context)
        XCTAssertEqual(logbook.ongoingSleep(for: baby, in: context), mom)
    }

    /// The Lock Screen timer, the Watch and the digest hear about it as they
    /// would about a timer that was just started.
    func testAResumedTimerRunsTheAfterSaveHooks() throws {
        let previous = (Logbook.timerChanged, Logbook.anyEntryLogged)
        defer { (Logbook.timerChanged, Logbook.anyEntryLogged) = previous }
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        let stopped = StoppedTimers(.nursing, for: baby, in: context)
        try logbook.endNursing(entry, at: start.addingTimeInterval(500), in: context)
        var timers: [(id: UUID, ended: Bool)] = [], refreshes = 0
        Logbook.timerChanged = { timers.append(($0.id, $1)) }
        Logbook.anyEntryLogged = { _, _ in refreshes += 1 }

        try logbook.resume(stopped, for: baby, in: context)
        XCTAssertEqual(timers.map(\.id), [entry.id])
        XCTAssertEqual(timers.map(\.ended), [false])
        XCTAssertEqual(refreshes, 1)
        try logbook.resume(stopped, for: baby, in: context)
        XCTAssertEqual(refreshes, 1, "already running, so there is nothing to do")
    }

    // MARK: When the save fails

    private struct DiskFull: Error {}
    private final class FlakyContext: NSManagedObjectContext, @unchecked Sendable {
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
