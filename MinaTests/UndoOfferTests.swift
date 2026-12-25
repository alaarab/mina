import CoreData
import XCTest
@testable import Mina

/// The offer itself: what is left of it after a tap, and when it is too late.
final class UndoOfferTests: XCTestCase {
    private struct DiskFull: LocalizedError { var errorDescription: String? { "The disk is full." } }
    private final class FlakyContext: NSManagedObjectContext, @unchecked Sendable {
        var failing = false
        override func save() throws {
            if failing { throw DiskFull() }
            try super.save()
        }
    }

    private var logbook: Logbook!
    private var context: FlakyContext!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = FlakyContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = logbook.persistence.container.persistentStoreCoordinator
        baby = try logbook.createBaby(name: "Test", birthDate: start, in: context)
    }

    private func count() -> Int { logbook.entries(for: baby, from: .distantPast, in: context).count }

    /// The deleted entry is nowhere but in the offer, so a failure keeps it.
    func testAFailedUndoCanBeTappedAgain() throws {
        let entry = try logbook.add(EntryDraft(kind: .bath, startedAt: start), to: baby, in: context)
        let deleted = DeletedEntry(entry)
        try logbook.delete(entry, in: context)
        let offer = UndoOffer(message: "Bath deleted") { try self.logbook.restore(deleted, to: self.baby, in: self.context) }

        context.failing = true
        let failure = try XCTUnwrap(offer.run())
        XCTAssertEqual(failure.reason, "The disk is full.")
        XCTAssertEqual(count(), 0)

        context.failing = false
        let again = try XCTUnwrap(failure.again)
        XCTAssertEqual(again.message, "Bath deleted")
        XCTAssertNotEqual(again.id, offer.id, "a new offer, with all its seconds")
        XCTAssertNil(again.run())
        XCTAssertEqual(count(), 1)
    }

    /// Switching tabs hides the bar and starts its clock again when it returns.
    func testTheTimeLeftCountsFromTheTap() {
        let offer = UndoOffer(message: "Woke up") {}
        XCTAssertEqual(offer.secondsLeft(assisted: false, at: offer.made), 8)
        XCTAssertEqual(offer.secondsLeft(assisted: false, at: offer.made.addingTimeInterval(6)), 2, accuracy: 0.001)
        XCTAssertEqual(offer.secondsLeft(assisted: false, at: offer.made.addingTimeInterval(7200)), 0)
        XCTAssertEqual(offer.secondsLeft(assisted: true, at: offer.made.addingTimeInterval(10)), 20, accuracy: 0.001)
    }

    // MARK: Too late

    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    /// "Woke up" at one hour, then the next nap from the widget or the Watch.
    /// Reopened, the first would run up to the second: three hours, not one.
    func testANapIsNotReopenedBehindANewerOne() throws {
        for kind in [EntryKind.sleep, .nursing] {
            let first = try kind == .sleep ? logbook.startSleep(for: baby, at: at(0), in: context).sleep : logbook.startNursing(side: .left, for: baby, at: at(0), in: context)
            var stopped = StoppedTimers(kind, for: baby, in: context)
            if kind == .sleep { try logbook.endSleep(for: baby, at: at(60), in: context) } else { try logbook.endNursing(first, at: at(60), in: context) }
            stopped.noteEnds()
            let second = try kind == .sleep ? logbook.startSleep(for: baby, at: at(180), in: context).sleep : logbook.startNursing(side: .right, for: baby, at: at(180), in: context)

            let offer = UndoOffer(message: "Stopped") { [stopped] in try self.logbook.resume(stopped, for: self.baby, in: self.context) }
            let refusal = try XCTUnwrap(offer.run())
            XCTAssertNil(refusal.again, "it would only be refused again")
            XCTAssertEqual(refusal.reason, "Another \(kind == .sleep ? "sleep" : "nursing session") has been logged since. To correct this one, tap it in the list.")
            XCTAssertEqual(first.duration(), 3600)
            XCTAssertNil(second.endedAt)
            XCTAssertFalse(context.hasChanges)
        }
    }

    func testAWakeTimeCorrectedSinceIsNotUndone() throws {
        let nap = try logbook.startSleep(for: baby, at: at(0), in: context).sleep
        var stopped = StoppedTimers(.sleep, for: baby, in: context)
        try logbook.endSleep(for: baby, at: at(60), in: context)
        stopped.noteEnds()
        nap.endedAt = at(50)
        try context.save()
        XCTAssertThrowsError(try logbook.resume(stopped, for: baby, in: context)) { XCTAssertTrue($0 is UndoRefusal) }
        XCTAssertEqual(nap.endedAt, at(50))
    }

    /// The other phone's timers, stopped along with this one, are not "newer".
    func testBothPhonesTimersStillReopen() throws {
        let mom = try logbook.add(EntryDraft(kind: .sleep, startedAt: at(0)), to: baby, in: context)
        let dad = try logbook.add(EntryDraft(kind: .sleep, startedAt: at(5)), to: baby, in: context)
        var stopped = StoppedTimers(.sleep, for: baby, in: context)
        try logbook.endSleep(for: baby, at: at(60), in: context)
        stopped.noteEnds()
        try logbook.resume(stopped, for: baby, in: context)
        XCTAssertEqual([mom.endedAt, dad.endedAt], [nil, nil])
    }

    /// "Sleep started" taken back after she has slept and woken is a nap gone.
    func testAnEntryIsOnlyTakenBackAsItWasLogged() throws {
        let nap = try logbook.add(EntryDraft(kind: .sleep, startedAt: at(0)), to: baby, in: context)
        let logged = LoggedEntry(nap)
        try logbook.endSleep(for: baby, at: at(60), in: context)
        XCTAssertThrowsError(try logbook.takeBack(logged, in: context)) {
            XCTAssertEqual($0.localizedDescription, "It has been changed since. To correct or delete it, tap it in the list.")
        }
        XCTAssertEqual(count(), 1)

        let diaper = LoggedEntry(try logbook.add(EntryDraft(kind: .diaper, startedAt: at(90)), to: baby, in: context))
        try logbook.takeBack(diaper, in: context)
        XCTAssertEqual(count(), 1)
        XCTAssertNoThrow(try logbook.takeBack(diaper, in: context), "already gone")
    }
}
