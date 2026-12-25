import CoreData
import XCTest
@testable import Mina

/// Moving a log into the shared one takes several saves, and any of them can
/// fail or be the last before the phone dies.
final class MergeStoppedHalfwayTests: XCTestCase {
    private struct DiskFull: Error {}
    private final class CountingContext: NSManagedObjectContext, @unchecked Sendable {
        var saves = 0
        var failingSave: Int?
        var beforeSave: () -> Void = {}
        override func save() throws {
            saves += 1
            if saves == failingSave { throw DiskFull() }
            beforeSave()
            try super.save()
        }
    }

    private var persistence: PersistenceController!
    private var logbook: Logbook!
    private var context: CountingContext!
    private var local: Baby!
    private var shared: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private let picture = EntryPhoto(full: Data(repeating: 7, count: 3000), thumb: Data([7, 1]))

    override func setUpWithError() throws { try makeLogs() }
    override func tearDown() { Prefs.selectedBabyID = nil }

    /// Three entries: a picture, one from before entries had ids, and one a
    /// newer version logged.
    private func makeLogs() throws {
        persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = CountingContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = persistence.container.persistentStoreCoordinator
        local = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        shared = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        var smile = EntryDraft(kind: .milestone, startedAt: start)
        smile.photo = picture
        try logbook.add(smile, to: local, in: context)
        let old = try logbook.add(EntryDraft(kind: .bottle, startedAt: start.addingTimeInterval(60)), to: local, in: context)
        old.id = nil
        let newer = try logbook.add(EntryDraft(kind: .diaper, startedAt: start.addingTimeInterval(120)), to: local, in: context)
        (newer.sideRaw, newer.diaperRaw) = ("cradle", "blowout")
        try context.save()
        context.saves = 0
        Prefs.selectedBabyID = local.id
    }

    private func entries(of baby: Baby) throws -> [LogEntry] {
        let request = LogEntry.request()
        request.predicate = NSPredicate(format: "baby == %@", baby)
        request.sortDescriptors = [NSSortDescriptor(key: "startedAt", ascending: true)]
        return try context.fetch(request)
    }

    private func assertComplete(_ entries: [LogEntry], _ message: String) {
        XCTAssertEqual(entries.map(\.kind), [.milestone, .bottle, .diaper], message)
        XCTAssertEqual(entries.first?.photo, picture.full, message)
        XCTAssertEqual(entries.last?.diaperRaw, "blowout", message)
        XCTAssertEqual(entries.last?.sideRaw, "cradle", message)
    }

    func testTheOldLogGoesOnlyOnceTheSharedOneIsSaved() throws {
        var deleted = false
        context.beforeSave = { [unowned self] in
            guard local.isDeleted else { return }
            deleted = true
            let copies = (try? entries(of: shared)) ?? []
            XCTAssertEqual(copies.count, 3)
            XCTAssertFalse(copies.contains(where: \.hasChanges), "still to be saved, in the save that deletes the original")
        }
        XCTAssertEqual(try logbook.merge(local, into: shared, in: context), 3)
        XCTAssertTrue(deleted)
        assertComplete(try entries(of: shared), "merged")
        XCTAssertEqual(try context.fetch(Baby.request()), [shared])
    }

    func testWhicheverSaveFailsNothingIsLostAndTryingAgainDoublesNothing() throws {
        XCTAssertEqual(try logbook.merge(local, into: shared, in: context), 3)
        let saves = context.saves
        XCTAssertGreaterThan(saves, 1)
        for failing in 1...saves {
            try makeLogs()
            context.failingSave = failing
            XCTAssertThrowsError(try logbook.merge(local, into: shared, in: context))
            XCTAssertFalse(context.hasChanges, "save \(failing)")
            assertComplete(try entries(of: local), "save \(failing)")
            // The parent goes on in whichever log is shown, so it has to be one that stays.
            let copied = try entries(of: shared)
            XCTAssertEqual(Prefs.selectedBabyID, copied.isEmpty ? local.id : shared.id, "save \(failing)")
            if !copied.isEmpty { assertComplete(copied, "save \(failing)") }

            XCTAssertEqual(try logbook.merge(local, into: shared, in: context), 3 - copied.count)
            assertComplete(try entries(of: shared), "again after save \(failing)")
            XCTAssertEqual(Set(try entries(of: shared).compactMap(\.id)).count, 3)
            XCTAssertEqual(try context.fetch(Baby.request()), [shared])
        }
    }

    /// Only the small picture is here. Kept as the full one, nobody would know.
    func testASmallPictureDoesNotPassForTheFullOne() throws {
        try entries(of: local).first?.photo = nil
        try context.save()
        try logbook.merge(local, into: shared, in: context)
        let copy = try XCTUnwrap(entries(of: shared).first)
        XCTAssertNil(copy.photo)
        XCTAssertEqual(copy.photoThumb, picture.thumb)
    }
}
