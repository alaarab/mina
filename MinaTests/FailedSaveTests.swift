import CoreData
import XCTest
@testable import Mina

/// A save can fail: the disk is full, the store is busy. The parent sees an
/// error and tries again, so nothing of the first try may be left behind.
final class FailedSaveTests: XCTestCase {
    private final class FlakyContext: NSManagedObjectContext, @unchecked Sendable {
        struct DiskFull: Error {}
        var failing = false
        override func save() throws {
            if failing { throw DiskFull() }
            try super.save()
        }
    }

    private var persistence: PersistenceController!
    private var logbook: Logbook!
    private var context: FlakyContext!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = FlakyContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = persistence.container.persistentStoreCoordinator
        baby = try logbook.createBaby(name: "Test", birthDate: start, in: context)
    }

    private func whileFailing(_ work: () throws -> Void) {
        context.failing = true
        defer { context.failing = false }
        XCTAssertThrowsError(try work())
        XCTAssertFalse(context.hasChanges, "a failed change must not wait for the next save")
    }

    func testTryingABottleAgainLogsItOnce() throws {
        var bottle = EntryDraft(kind: .bottle, startedAt: start)
        bottle.amountML = 120
        whileFailing { try logbook.add(bottle, to: baby, in: context) }
        try logbook.add(bottle, to: baby, in: context)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 1)
    }

    func testAFailedDeleteKeepsTheEntry() throws {
        var note = EntryDraft(kind: .note, startedAt: start)
        note.note = "First smile"
        let entry = try logbook.add(note, to: baby, in: context)
        whileFailing { try logbook.delete(entry, in: context) }
        try logbook.add(EntryDraft(kind: .bath, startedAt: start), to: baby, in: context)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).compactMap(\.note), ["First smile"])
    }

    func testAFailedStopLeavesTheTimerRunning() throws {
        let sleep = try logbook.add(EntryDraft(kind: .sleep, startedAt: start), to: baby, in: context)
        let nursing = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        let later = start.addingTimeInterval(600)
        whileFailing { try logbook.endSleep(for: baby, at: later, in: context) }
        whileFailing { try logbook.endNursing(nursing, at: later, in: context) }
        XCTAssertEqual(logbook.ongoingSleep(for: baby, in: context), sleep)
        XCTAssertEqual(logbook.ongoingNursing(for: baby, in: context), nursing)
        try logbook.endNursing(nursing, at: later, in: context)
        XCTAssertEqual(nursing.label, "left 10m")
    }

    func testAFailedImportCanBeRepeated() throws {
        try logbook.add(EntryDraft(kind: .diaper, startedAt: start), to: baby, in: context)
        var file = try Backup.makeFile(baby: baby, in: context)
        for index in file.entries.indices { file.entries[index].id = UUID() }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(file)
        whileFailing { try Backup.importData(data, into: baby, in: context) }
        XCTAssertEqual(try Backup.importData(data, into: baby, in: context), 1)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 2)
    }
}
