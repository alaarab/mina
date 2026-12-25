import CoreData
import XCTest
@testable import Mina

/// Ada's log is shared by the other parent. This parent's own file didn't open.
/// A new baby went into the only one that did: the other parent's phone.
final class OwnLogClosedTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws {
        Prefs.selectedBabyID = nil
        try FileManager.default.removeItem(at: folder)
    }

    private func close(_ persistence: PersistenceController) throws {
        let coordinator = persistence.container.persistentStoreCoordinator
        for store in coordinator.persistentStores { try coordinator.remove(store) }
    }
    private func setReadable(_ readable: Bool) throws {
        try FileManager.default.setAttributes([.posixPermissions: readable ? 0o644 : 0], ofItemAtPath: folder.appendingPathComponent("Mina.sqlite").path)
    }

    func testANewBabyNeverGoesIntoTheOtherParentsLog() throws {
        let before = PersistenceController(cloud: false, folder: folder), writing = before.container.viewContext
        let ada = NSEntityDescription.insertNewObject(forEntityName: "Baby", into: writing) as! Baby
        ada.id = UUID()
        ada.name = "Ada"
        writing.assign(ada, to: try XCTUnwrap(before.sharedStore))
        try writing.save()
        // For the first screen: a log of this parent's that is gone.
        let backups = AutoBackup(root: folder.appendingPathComponent("Backups"))
        let old = try Logbook(persistence: before).createBaby(name: "Olivia", birthDate: .now, in: writing)
        try Logbook(persistence: before).add(EntryDraft(kind: .bath), to: old, in: writing)
        XCTAssertNotNil(try backups.save(old, in: writing, isLast: true))
        writing.delete(old)
        try writing.save()
        try close(before)

        try setReadable(false)
        let persistence = PersistenceController(cloud: false, folder: folder)
        defer { try? close(persistence) }
        let logbook = Logbook(persistence: persistence), context = persistence.container.viewContext
        XCTAssertNil(persistence.privateStore)
        XCTAssertEqual(logbook.currentBaby(in: context)?.displayName, "Ada")

        XCTAssertThrowsError(try logbook.createBaby(name: "Bea", birthDate: .now, in: context)) { XCTAssertTrue($0 is OwnLogClosed, "\($0)") }
        XCTAssertFalse(context.hasChanges)
        XCTAssertEqual(try context.fetch(Baby.request()).map(\.displayName), ["Ada"])

        let shown = try XCTUnwrap(logbook.currentBaby(in: context))
        context.delete(shown)
        try context.save()
        XCTAssertThrowsError(try backups.putBack(backups.lostLogs(), logbook: logbook, in: context)) { XCTAssertTrue($0 is OwnLogClosed, "\($0)") }
        XCTAssertFalse(context.hasChanges)
        XCTAssertEqual(try context.count(for: Baby.request()), 0)

        // Free again, it opens by itself, and she goes where she belongs.
        try setReadable(true)
        let bea = try logbook.createBaby(name: "Bea", birthDate: .now, in: context)
        XCTAssertNil(persistence.loadError)
        XCTAssertTrue(bea.objectID.persistentStore === persistence.privateStore)
    }
}
