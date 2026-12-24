import CoreData
import XCTest
@testable import Mina

/// "Merge into the shared log" copies a picture from one store into another and
/// then deletes the original, against real files. The other tests keep the log
/// in memory, where a picture never leaves for a file of its own.
final class MergePhotoOnDiskTests: XCTestCase {
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    override func setUp() { (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil) }
    override func tearDown() { (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks }

    func testAPictureSurvivesTheMergeBetweenStores() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("mina-merge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let logbook = Logbook(persistence: PersistenceController(inMemory: true))
        let full = Data((0..<600_000).map { UInt8(truncatingIfNeeded: ($0 &* 31) ^ ($0 >> 8)) })

        func launch(_ work: (NSManagedObjectContext, [NSPersistentStore]) throws -> Void) throws {
            let container = NSPersistentContainer(name: "MergePhoto", managedObjectModel: MinaModel.model)
            let urls = ["Mina.sqlite", "Mina-shared.sqlite"].map { directory.appendingPathComponent($0) }
            container.persistentStoreDescriptions = urls.map { url in
                let description = NSPersistentStoreDescription(url: url)
                description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
                return description
            }
            var failure: Error?
            container.loadPersistentStores { _, error in failure = failure ?? error }
            if let failure { throw failure }
            let coordinator = container.persistentStoreCoordinator
            try work(container.viewContext, urls.compactMap { coordinator.persistentStore(for: $0) })
            container.viewContext.reset()
            for store in coordinator.persistentStores { try coordinator.remove(store) }
        }

        try launch { context, stores in
            for (name, store) in zip(["Local", "Shared"], stores) {
                let baby = NSEntityDescription.insertNewObject(forEntityName: "Baby", into: context) as! Baby
                baby.id = UUID()
                baby.name = name
                context.assign(baby, to: store)
            }
            try context.save()
            let local = try XCTUnwrap(context.fetch(Baby.request()).first { $0.name == "Local" })
            var draft = EntryDraft(kind: .note)
            draft.photo = EntryPhoto(full: full, thumb: Data([1, 2, 3]))
            try logbook.add(draft, to: local, in: context)
        }
        try launch { context, _ in
            let babies = try context.fetch(Baby.request())
            let local = try XCTUnwrap(babies.first { $0.name == "Local" }), shared = try XCTUnwrap(babies.first { $0.name == "Shared" })
            XCTAssertEqual(try logbook.merge(local, into: shared, in: context), 1)
        }
        try launch { context, _ in
            let entry = try XCTUnwrap(context.fetch(LogEntry.request()).first)
            XCTAssertEqual(entry.baby?.name, "Shared")
            XCTAssertEqual(entry.photo, full)
        }
    }

    /// The first screen saves a log from a backup together with its first
    /// entries. They have to go to its own store: a relationship can't cross two.
    func testALogPutBackLandsInTheParentsOwnStore() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("mina-putback-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: directory)
            Prefs.selectedBabyID = nil
        }
        let persistence = PersistenceController(cloud: false, folder: directory)
        XCTAssertNotNil(persistence.sharedStore)
        let logbook = Logbook(persistence: persistence), context = persistence.newBackgroundContext()
        let backups = AutoBackup(root: directory.appendingPathComponent("Backups"))
        try context.performAndWait {
            let baby = try logbook.createBaby(name: "Olivia", birthDate: .now, in: context)
            try logbook.add(EntryDraft(kind: .bath), to: baby, in: context)
            XCTAssertNotNil(try backups.save(baby, in: context, isLast: true))
            context.delete(baby)
            try context.save()

            XCTAssertNil(try backups.putBack(backups.lostLogs(), logbook: logbook, in: context))
            let entry = try XCTUnwrap(context.fetch(LogEntry.request()).first)
            XCTAssertEqual(entry.baby?.name, "Olivia")
            XCTAssertEqual(entry.objectID.persistentStore, persistence.privateStore)
            XCTAssertEqual(entry.baby?.objectID.persistentStore, persistence.privateStore)
        }
    }
}
