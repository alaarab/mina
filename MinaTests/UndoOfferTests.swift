import CoreData
import XCTest
@testable import Mina

/// The offer itself: what is left of it after a tap, and when it is too late.
final class UndoOfferTests: XCTestCase {
    private struct DiskFull: LocalizedError { var errorDescription: String? { "The disk is full." } }
    private final class FlakyContext: NSManagedObjectContext {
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
        let again = failure.again
        XCTAssertEqual(again.message, "Bath deleted")
        XCTAssertNotEqual(again.id, offer.id, "a new offer, with all its seconds")
        XCTAssertNil(again.run())
        XCTAssertEqual(count(), 1)
    }
}
