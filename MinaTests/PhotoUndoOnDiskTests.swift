import CoreData
import XCTest
@testable import Mina

/// Undo with a picture, against a real store on disk. The other tests keep the
/// log in memory, where a picture never leaves for a file of its own.
final class PhotoUndoOnDiskTests: XCTestCase {
    private var directory: URL!
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)

    override func setUpWithError() throws {
        // The host app's hooks go on working with a store this test has closed.
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("mina-photo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }
    override func tearDown() {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks
        try? FileManager.default.removeItem(at: directory)
    }

    /// The store as a fresh launch opens it, so nothing is left in memory.
    private func launch(_ work: (NSManagedObjectContext) throws -> Void) throws {
        let container = NSPersistentContainer(name: "PhotoUndo", managedObjectModel: MinaModel.model)
        let description = NSPersistentStoreDescription(url: directory.appendingPathComponent("log.sqlite"))
        // As in PersistenceController, in case it changes when a file goes.
        description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        container.persistentStoreDescriptions = [description]
        var failure: Error?
        container.loadPersistentStores { _, error in failure = error }
        if let failure { throw failure }
        defer {
            container.viewContext.reset()
            for store in container.persistentStoreCoordinator.persistentStores { try? container.persistentStoreCoordinator.remove(store) }
        }
        try work(container.viewContext)
    }

    func testAPictureComesBackAfterADeleteOnALaterLaunch() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true))
        // Big enough that Core Data keeps it outside the database.
        let full = Data((0..<600_000).map { UInt8(truncatingIfNeeded: ($0 &* 31) ^ ($0 >> 8)) })
        let thumb = Data([1, 2, 3])

        try launch { context in
            let baby = NSEntityDescription.insertNewObject(forEntityName: "Baby", into: context) as! Baby
            baby.id = UUID()
            baby.name = "Test"
            var draft = EntryDraft(kind: .note)
            draft.note = "First smile"
            draft.photo = EntryPhoto(full: full, thumb: thumb)
            try logbook.add(draft, to: baby, in: context)
        }
        try launch { context in
            let entry = try XCTUnwrap(context.fetch(LogEntry.request()).first)
            let baby = try XCTUnwrap(entry.baby)
            let deleted = DeletedEntry(entry)
            try logbook.delete(entry, in: context)
            XCTAssertEqual(try context.count(for: LogEntry.request()), 0)
            try logbook.restore(deleted, to: baby, in: context)
        }
        try launch { context in
            let entry = try XCTUnwrap(context.fetch(LogEntry.request()).first)
            XCTAssertEqual(entry.note, "First smile")
            XCTAssertEqual(entry.photo, full)
            XCTAssertEqual(entry.photoThumb, thumb)
        }
    }
}
