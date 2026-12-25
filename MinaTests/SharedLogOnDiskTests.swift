import CoreData
import XCTest
@testable import Mina

/// With both files, as on a parent's phone who was invited: Ada's log is the other
/// parent's. What is logged for her has to go into the shared file, or it never
/// leaves this phone. Nothing in memory can tell: there it is all one file.
final class SharedLogOnDiskTests: XCTestCase {
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private var folder: URL!

    override func setUpWithError() throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks
        Prefs.selectedBabyID = nil
        try FileManager.default.removeItem(at: folder)
    }

    @MainActor func testWhatIsLoggedForHerGoesIntoTheSharedFile() async throws {
        let persistence = PersistenceController(cloud: false, folder: folder)
        defer {
            let coordinator = persistence.container.persistentStoreCoordinator
            for store in coordinator.persistentStores { try? coordinator.remove(store) }
        }
        let logbook = Logbook(persistence: persistence), context = persistence.container.viewContext
        let shared = try XCTUnwrap(persistence.sharedStore)
        let bea = try logbook.createBaby(name: "Bea", birthDate: .now, in: context)
        let ada = NSEntityDescription.insertNewObject(forEntityName: "Baby", into: context) as! Baby
        ada.id = UUID()
        ada.name = "Ada"
        context.assign(ada, to: shared)
        try context.save()
        XCTAssertTrue(persistence.isShared(ada))
        XCTAssertFalse(persistence.isShared(bea))

        let bath = try logbook.add(EntryDraft(kind: .bath), to: ada, in: context)
        XCTAssertTrue(bath.objectID.persistentStore === shared)
        XCTAssertTrue(try logbook.add(EntryDraft(kind: .bath), to: bea, in: context).objectID.persistentStore === persistence.privateStore)

        // From a backup of hers as well.
        let file = try Backup.encode(try Backup.makeFile(baby: ada, in: context), as: [])
        try logbook.delete(bath, in: context)
        XCTAssertEqual(try Backup.importData(file, into: ada, in: context), 1)
        let hers = try context.fetch(LogEntry.request()).filter { $0.baby == ada }
        XCTAssertEqual(hers.count, 1)
        XCTAssertTrue(hers.allSatisfy { persistence.isShared($0) })

        // The other parent's log can be left, under Sharing, and not removed.
        XCTAssertEqual(RemoveBaby.offer(for: ada, in: context, persistence: persistence, isInStep: true), .no)
        XCTAssertEqual(RemoveBaby.offer(for: bea, in: context, persistence: persistence, isInStep: true), .yes)
    }
}
