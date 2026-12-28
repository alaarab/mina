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

        try PersistenceController.moveLegacyStores(from: old, into: new)

        XCTAssertFalse(files.fileExists(atPath: old.appendingPathComponent("Mina.sqlite").path))
        XCTAssertFalse(files.fileExists(atPath: new.appendingPathComponent("Mina.sqlite-wal").path), "One file is enough")
        let after = PersistenceController(cloud: false, folder: new)
        let babies = try after.container.viewContext.fetch(NSFetchRequest<Baby>(entityName: "Baby"))
        XCTAssertEqual(babies.map(\.name), ["Ada"])
    }

    func testAnUnreadableStoreIsNotInstalled() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let old = root.appendingPathComponent("old"), new = root.appendingPathComponent("new")
        defer { try? files.removeItem(at: root) }
        for folder in [old, new] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        let source = old.appendingPathComponent("Mina.sqlite")
        let data = Data("not a store".utf8)
        try data.write(to: source)
        XCTAssertThrowsError(try PersistenceController.moveLegacyStores(from: old, into: new))
        XCTAssertEqual(try Data(contentsOf: source), data)
        XCTAssertFalse(files.fileExists(atPath: new.appendingPathComponent("Mina.sqlite").path))
    }

    func testAnUnrelatedDestinationIsNeverReplaced() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let old = root.appendingPathComponent("old"), new = root.appendingPathComponent("new")
        for folder in [old, new] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: MinaModel.model)
        let source = old.appendingPathComponent("Mina.sqlite")
        let store = try coordinator.addPersistentStore(type: .sqlite, at: source)
        try coordinator.remove(store)
        let target = new.appendingPathComponent("Mina.sqlite")
        let data = Data("another log".utf8)
        try data.write(to: target)
        XCTAssertThrowsError(try PersistenceController.moveLegacyStores(from: old, into: new))
        XCTAssertEqual(try Data(contentsOf: target), data)
        XCTAssertTrue(files.fileExists(atPath: source.path))
    }

    func testRestartAtEveryStepOfEitherMove() throws {
        struct Interrupted: Error {}
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let running = root.appendingPathComponent("running")
        try files.createDirectory(at: running, withIntermediateDirectories: true)
        let before = PersistenceController(cloud: false, folder: running)
        let context = before.container.viewContext
        let names = ["Mina.sqlite", "Mina-shared.sqlite"]
        for store in [try XCTUnwrap(before.privateStore), try XCTUnwrap(before.sharedStore)] {
            let baby = Baby(context: context)
            baby.name = store.url?.lastPathComponent
            context.assign(baby, to: store)
            let entry = LogEntry(context: context)
            entry.label = baby.name
            entry.baby = baby
            context.assign(entry, to: store)
        }
        try context.save()
        for name in names {
            for step in PersistenceController.MoveStep.allCases {
                let trial = root.appendingPathComponent("\(name)-\(step)")
                let old = trial.appendingPathComponent("old"), new = trial.appendingPathComponent("new")
                try files.createDirectory(at: new, withIntermediateDirectories: true)
                try files.copyItem(at: running, to: old)
                XCTAssertThrowsError(try PersistenceController.moveLegacyStores(from: old, into: new) {
                    guard $0 == name && $1 == step else { return }
                    // Leave a torn copy at each place where copying can be interrupted.
                    if step == .copied {
                        try Data().write(to: new.appendingPathComponent(".moving-\(name)/\(name)"))
                    } else if step == .ready {
                        try Data().write(to: new.appendingPathComponent(name))
                    } else if step == .cleaned {
                        try files.removeItem(at: old.appendingPathComponent(name))
                    }
                    throw Interrupted()
                }) { XCTAssertTrue($0 is Interrupted, "\(name) \(step): \($0)") }

                try PersistenceController.moveLegacyStores(from: old, into: new)
                try PersistenceController.moveLegacyStores(from: old, into: new)
                let after = PersistenceController(cloud: false, folder: new)
                XCTAssertNil(after.loadError)
                let entries = try after.container.viewContext.fetch(LogEntry.request())
                XCTAssertEqual(entries.compactMap(\.label).sorted(), names.sorted(), "\(name) \(step)")
                for entry in entries {
                    XCTAssertEqual(entry.baby?.name, entry.label)
                    XCTAssertEqual(entry.objectID.persistentStore?.url?.lastPathComponent, entry.label)
                }
                for file in names { XCTAssertFalse(files.fileExists(atPath: old.appendingPathComponent(file).path)) }
            }
        }
    }
}
