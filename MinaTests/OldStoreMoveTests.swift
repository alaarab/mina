import CoreData
import XCTest
@testable import Mina

/// The log of the first build moves to where the widgets can read it.
final class OldStoreMoveTests: XCTestCase {
    func testEntriesOnlyInTheJournalMoveWithTheFile() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let running = root.appendingPathComponent("running"), old = root.appendingPathComponent("old")
        let new = root.appendingPathComponent("new")
        for folder in [running, old, new] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        defer { try? files.removeItem(at: root) }

        // Copied while the log is open: what is left when the app is stopped.
        let before = PersistenceController(cloud: false, folder: running)
        _ = try Logbook(persistence: before).createBaby(name: "Ada", birthDate: .now, in: before.container.viewContext)
        try before.container.viewContext.save()
        for name in try files.contentsOfDirectory(atPath: running.path) where name.hasPrefix("Mina") {
            try files.copyItem(at: running.appendingPathComponent(name), to: old.appendingPathComponent(name))
        }
        let journal = try files.attributesOfItem(atPath: old.appendingPathComponent("Mina.sqlite-wal").path)
        XCTAssertGreaterThan(try XCTUnwrap(journal[.size] as? Int), 0)

        PersistenceController.moveLegacyStores(from: old, into: new)

        XCTAssertFalse(files.fileExists(atPath: old.appendingPathComponent("Mina.sqlite").path))
        XCTAssertFalse(files.fileExists(atPath: new.appendingPathComponent("Mina.sqlite-wal").path), "One file is enough")
        let after = PersistenceController(cloud: false, folder: new)
        let babies = try after.container.viewContext.fetch(NSFetchRequest<Baby>(entityName: "Baby"))
        XCTAssertEqual(babies.map(\.name), ["Ada"])
    }
}
