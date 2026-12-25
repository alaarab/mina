import CoreData
import XCTest
@testable import Mina

/// Two years of pictures are more than iOS lets Mina hold. Moved all in one
/// save, a merge would be ended halfway every time, and start from nothing again.
final class MergeInPartsTests: XCTestCase {
    private struct Killed: Error {}
    private final class CountingContext: NSManagedObjectContext, @unchecked Sendable {
        var picturesPerSave: [Int] = []
        var failingSave: Int?
        override func save() throws {
            if picturesPerSave.count + 1 == failingSave { throw Killed() }
            let changed = ((try? fetch(LogEntry.request())) ?? []).filter { $0.photo != nil && $0.hasChanges }
            picturesPerSave.append(changed.count)
            try super.save()
        }
    }

    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private var logbook: Logbook!
    private var context: CountingContext!
    private var local: Baby!
    private var shared: Baby!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = CountingContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = logbook.persistence.container.persistentStoreCoordinator
        local = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        shared = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        for index in 0..<8 {
            var smile = EntryDraft(kind: .milestone, startedAt: start + Double(index) * 60)
            smile.photo = EntryPhoto(full: Data(repeating: UInt8(index), count: 4_000_000), thumb: Data([UInt8(index)]))
            try logbook.add(smile, to: local, in: context, save: false)
        }
        try context.save()
        context.picturesPerSave = []
        Prefs.selectedBabyID = local.id
    }

    override func tearDown() { Prefs.selectedBabyID = nil }

    private func pictures(of baby: Baby) -> [UInt8] { logbook.entries(for: baby, from: .distantPast, in: context).compactMap { $0.photo?.first }.sorted() }

    func testAFewPicturesAreSavedAtATime() throws {
        XCTAssertEqual(try logbook.merge(local, into: shared, in: context), 8)
        XCTAssertLessThanOrEqual(try XCTUnwrap(context.picturesPerSave.dropLast().max()), 3, "\(context.picturesPerSave)")
        XCTAssertEqual(pictures(of: shared), Array(0..<8))
        XCTAssertEqual(try context.fetch(Baby.request()), [shared])
    }

    func testEndedAtAnySaveItGoesOnFromThere() throws {
        try logbook.merge(local, into: shared, in: context)
        let saves = context.picturesPerSave.count
        for failing in 1...saves {
            try setUpWithError()
            context.failingSave = failing
            XCTAssertThrowsError(try logbook.merge(local, into: shared, in: context))
            XCTAssertEqual(pictures(of: local), Array(0..<8), "save \(failing)")
            let copied = pictures(of: shared).count
            // Until all of it is there, the parent goes on in the log that has it all.
            XCTAssertEqual(Prefs.selectedBabyID, copied < 8 ? local.id : shared.id, "save \(failing)")
            context.failingSave = nil
            XCTAssertEqual(try logbook.merge(local, into: shared, in: context), 8 - copied)
            XCTAssertEqual(pictures(of: shared), Array(0..<8), "save \(failing)")
        }
    }

    /// What is saved a bit at a time could take the last of the room with it.
    /// Then the next feed can't be saved.
    func testItStopsWhileThereIsRoomForTheNextFeed() throws {
        var backups = AutoBackup(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: backups.root) }
        var free = AutoBackup.roomForTheLog + 25_000_000
        backups.freeSpace = { _ in free -= 10_000_000; return free }
        XCTAssertThrowsError(try MergeOffer(local: local, shared: shared).merge(in: context, logbook: logbook, backups: backups)) {
            XCTAssertTrue($0.localizedDescription.contains("too full"), $0.localizedDescription)
        }
        XCTAssertLessThan(pictures(of: shared).count, 8)
        XCTAssertEqual(pictures(of: local), Array(0..<8))
        backups.freeSpace = { _ in 10_000_000_000 }
        try MergeOffer(local: local, shared: shared).merge(in: context, logbook: logbook, backups: backups)
        XCTAssertEqual(pictures(of: shared), Array(0..<8))
    }
}
