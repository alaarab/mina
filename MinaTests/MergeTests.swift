import CoreData
import XCTest
@testable import Mina

/// Merging deletes the local log afterwards, so whatever the copy misses is gone.
final class MergeTests: XCTestCase {
    private var persistence: PersistenceController!
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var local: Baby!
    private var shared: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = persistence.container.viewContext
        local = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        shared = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        Prefs.selectedBabyID = nil
    }

    override func tearDown() { Prefs.selectedBabyID = nil }

    private func inShared() throws -> [LogEntry] {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@", shared)
        return try context.fetch(request)
    }

    /// The other parent already imported this phone's backup into the shared log.
    func testEntriesTheSharedLogAlreadyHasAreNotAddedTwice() throws {
        try logbook.add(EntryDraft(kind: .bottle, startedAt: start), to: local, in: context)
        XCTAssertEqual(try Backup.importData(try Backup.exportData(baby: local, in: context), into: shared, in: context), 1)
        try logbook.add(EntryDraft(kind: .diaper, startedAt: start.addingTimeInterval(60)), to: local, in: context)
        XCTAssertEqual(try logbook.merge(local, into: shared, in: context), 1)
        XCTAssertEqual(try inShared().map(\.kind), [.diaper, .bottle])
        XCTAssertEqual(try context.fetch(Baby.request()), [shared])
    }

    func testEntriesMoveAsTheyWereStored() throws {
        let undated = try logbook.add(EntryDraft(kind: .note), to: local, in: context)
        undated.startedAt = nil
        undated.note = "no date"
        let newer = try logbook.add(EntryDraft(kind: .note, startedAt: start), to: local, in: context)
        newer.kindRaw = "swim"  // logged by a version newer than this one
        newer.deviceID = "other-phone"
        newer.createdAt = start
        let ids = Set([undated.id, newer.id])
        try context.save()

        XCTAssertEqual(try logbook.merge(local, into: shared, in: context), 2)
        let moved = try inShared()
        XCTAssertEqual(Set(moved.map(\.id)), ids)
        XCTAssertNil(moved.first { $0.note == "no date" }?.startedAt)
        let swim = try XCTUnwrap(moved.first { $0.kindRaw == "swim" })
        XCTAssertEqual(swim.deviceID, "other-phone")
        XCTAssertEqual(swim.createdAt, start)
    }

    func testTheSharedLogIsShownAfterwards() throws {
        Prefs.selectedBabyID = local.id
        try logbook.merge(local, into: shared, in: context)
        XCTAssertEqual(Prefs.selectedBabyID, shared.id)
    }
}
