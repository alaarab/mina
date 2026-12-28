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

    private func trial() throws -> (URL, URL) {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try files.removeItem(at: root) }
        let old = root.appendingPathComponent("old"), new = root.appendingPathComponent("new")
        for folder in [old, new] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        return (old, new)
    }

    private func add(_ name: String, to stack: PersistenceController) throws {
        let context = stack.container.viewContext
        let baby = Baby(context: context)
        baby.name = name
        context.assign(baby, to: try XCTUnwrap(stack.privateStore))
        try context.save()
    }

    private func names(_ stack: PersistenceController) throws -> [String] {
        try stack.container.viewContext.fetch(Baby.request()).compactMap(\.name).sorted()
    }

    private func close(_ stack: PersistenceController) throws {
        stack.container.viewContext.reset()
        let coordinator = stack.container.persistentStoreCoordinator
        for store in coordinator.persistentStores { try coordinator.remove(store) }
    }

    private func seed(_ folder: URL, _ name: String) throws {
        let stack = PersistenceController(cloud: false, folder: folder)
        try add(name, to: stack)
        try close(stack)
    }

    func testLeftoverJournalCannotHideTheCurrentLog() throws {
        for bytes in [Data(), Data("detached".utf8)] {
            let (old, new) = try trial()
            try seed(new, "Current")
            let journal = old.appendingPathComponent("Mina.sqlite-wal")
            try bytes.write(to: journal)
            for _ in 0..<2 { try PersistenceController.moveLegacyStores(from: old, into: new) }
            let stack = PersistenceController(cloud: false, folder: new, legacyFolder: old)
            XCTAssertNil(stack.loadError)
            XCTAssertEqual(try names(stack), ["Current"])
            XCTAssertEqual(try Data(contentsOf: journal), bytes)
        }
    }

    func testUpgradeAfterThePreviousSingleFileMove() throws {
        let (old, new) = try trial()
        let live = old.appendingPathComponent("live")
        try FileManager.default.createDirectory(at: live, withIntermediateDirectories: true)
        let stack = PersistenceController(cloud: false, folder: live)
        try add("Recent", to: stack)
        for suffix in ["", "-wal", "-shm"] {
            let file = "Mina.sqlite" + suffix
            try FileManager.default.copyItem(at: live.appendingPathComponent(file), to: old.appendingPathComponent(file))
        }
        let source = old.appendingPathComponent("Mina.sqlite")
        XCTAssertTrue(PersistenceController.foldJournal(of: source))
        try FileManager.default.moveItem(at: source, to: new.appendingPathComponent("Mina.sqlite"))
        let after = PersistenceController(cloud: false, folder: new, legacyFolder: old)
        XCTAssertNil(after.loadError)
        XCTAssertEqual(try names(after), ["Recent"])
    }

    func testBothLogsExistAndOldOneIsLeftForRecovery() throws {
        let (old, new) = try trial()
        try seed(old, "Old")
        try seed(new, "New")
        let source = old.appendingPathComponent("Mina.sqlite")
        let bytes = try Data(contentsOf: source)
        let stack = PersistenceController(cloud: false, folder: new, legacyFolder: old)
        XCTAssertNil(stack.loadError)
        XCTAssertEqual(try names(stack), ["New"])
        try add("Another", to: stack)
        XCTAssertEqual(try names(stack), ["Another", "New"])
        XCTAssertTrue(stack.recoveryFiles(old: true).contains(source))
        XCTAssertTrue(stack.recoveryFiles(old: false).isEmpty)
        XCTAssertEqual(try Data(contentsOf: source), bytes)
    }

    func testBadSharedLogDoesNotBlockPrivateWritesOrRetry() throws {
        let (old, new) = try trial()
        try seed(old, "First")
        let broken = old.appendingPathComponent("Mina-shared.sqlite")
        let original = try Data(contentsOf: broken)
        let bytes = Data("broken".utf8)
        try bytes.write(to: broken)
        let stack = PersistenceController(cloud: false, folder: new, legacyFolder: old)
        XCTAssertNotNil(stack.loadError)
        XCTAssertNil(stack.sharedStore)
        try add("Second", to: stack)
        XCTAssertEqual(try names(stack), ["First", "Second"])
        XCTAssertEqual(try Data(contentsOf: broken), bytes)
        XCTAssertTrue(stack.recoveryFiles(old: true).contains(broken))
        try original.write(to: broken)
        stack.openMissingStores()
        XCTAssertNil(stack.loadError)
        XCTAssertNotNil(stack.sharedStore)
        XCTAssertEqual(try names(stack), ["First", "Second"])
    }

    func testBothUnavailableCanBeExportedAndRetried() throws {
        let (old, new) = try trial()
        let files = ["Mina.sqlite", "Mina-shared.sqlite"].map { old.appendingPathComponent($0) }
        for file in files { try Data("broken".utf8).write(to: file) }
        let stack = PersistenceController(cloud: false, folder: new, legacyFolder: old)
        XCTAssertNotNil(stack.loadError)
        XCTAssertTrue(stack.container.persistentStoreCoordinator.persistentStores.isEmpty)
        XCTAssertTrue(files.allSatisfy { stack.recoveryFiles(old: true).contains($0) })
        for file in files { try FileManager.default.removeItem(at: file) }
        try seed(old, "Recovered")
        stack.openMissingStores()
        XCTAssertNil(stack.loadError)
        XCTAssertEqual(try names(stack), ["Recovered"])
    }

    func testStaleCopyWithTheSameIdentityIsRejected() throws {
        let (old, new) = try trial()
        try seed(old, "First")
        let source = old.appendingPathComponent("Mina.sqlite")
        XCTAssertTrue(PersistenceController.foldJournal(of: source))
        let stale = try Data(contentsOf: source)
        try seed(old, "Second")
        var replaced = false
        XCTAssertThrowsError(try PersistenceController.moveLegacyStores(from: old, into: new) { name, step in
            if name == "Mina.sqlite", step == .copied {
                let staged = new.appendingPathComponent(".moving-Mina.sqlite/Mina.sqlite")
                XCTAssertTrue(PersistenceController.foldJournal(of: staged))
                try stale.write(to: staged)
                replaced = true
            }
        })
        XCTAssertTrue(replaced)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        let stack = PersistenceController(cloud: false, folder: new, legacyFolder: old)
        XCTAssertNil(stack.loadError)
        XCTAssertEqual(try names(stack), ["First", "Second"])
    }

    func testFullDiskKeepsTheOriginalWritableUntilNextLaunch() throws {
        try checkEveryStep { throw CocoaError(.fileWriteOutOfSpace) }
    }

    func testEveryStepWithUnknownFailurePermissionAndBadPageCount() throws {
        struct Failed: Error {}
        let (old, _) = try trial()
        try seed(old, "First")
        let damaged = old.appendingPathComponent("Mina.sqlite")
        XCTAssertTrue(PersistenceController.foldJournal(of: damaged))
        let file = try FileHandle(forWritingTo: damaged)
        try file.seek(toOffset: 36)
        try file.write(contentsOf: Data([0, 0, 0, 3]))
        try file.close()
        let denied = old.appendingPathComponent("unreadable")
        try Data([1]).write(to: denied)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: denied.path)
        for fault: () throws -> Void in [
            { throw Failed() },
            { _ = try Data(contentsOf: denied) },
            { _ = try PersistenceController.snapshot(damaged) },
        ] {
            try checkEveryStep(fault)
        }

        let (_, new) = try trial()
        let stack = PersistenceController(cloud: false, folder: new, legacyFolder: old)
        XCTAssertEqual(stack.privateStore?.url?.path, damaged.path)
        XCTAssertEqual(try names(stack), ["First"])
        try add("Second", to: stack)
        XCTAssertEqual(try names(stack), ["First", "Second"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: damaged.path))
    }

    func checkEveryStep(_ fail: @escaping () throws -> Void) throws {
        for stop in PersistenceController.MoveStep.allCases {
            let (old, new) = try trial()
            try seed(old, "First")
            var interrupted = false
            let stack = PersistenceController(cloud: false, folder: new, legacyFolder: old) { name, step in
                guard name == "Mina.sqlite", step == stop else { return }
                do { try fail() } catch { interrupted = true; throw error }
            }
            XCTAssertTrue(interrupted, "\(stop)")
            let current: URL
            switch stop {
            case .staging, .copied, .ready, .installed, .synced: current = old
            case .verified, .cleaned, .retired, .finished: current = new
            }
            XCTAssertNil(stack.loadError, "\(stop)")
            XCTAssertEqual(stack.privateStore?.url?.path, current.appendingPathComponent("Mina.sqlite").path, "\(stop)")
            XCTAssertEqual(try names(stack), ["First"])
            try add("Second", to: stack)
            try close(stack)
            let after = PersistenceController(cloud: false, folder: new, legacyFolder: old)
            XCTAssertNil(after.loadError)
            XCTAssertEqual(after.privateStore?.url?.path, new.appendingPathComponent("Mina.sqlite").path)
            XCTAssertEqual(try names(after), ["First", "Second"], "\(stop)")
            XCTAssertFalse(FileManager.default.fileExists(atPath: old.appendingPathComponent("Mina.sqlite").path))
        }
    }

    func testTornReadyMarkerIsRebuilt() throws {
        let (old, new) = try trial()
        try seed(old, "First")
        XCTAssertThrowsError(try PersistenceController.moveLegacyStores(from: old, into: new) { name, step in
            if name == "Mina.sqlite", step == .ready { throw CocoaError(.fileWriteUnknown) }
        })
        try Data().write(to: new.appendingPathComponent(".moving-Mina.sqlite/ready"))
        let stack = PersistenceController(cloud: false, folder: new, legacyFolder: old)
        XCTAssertEqual(stack.privateStore?.url?.path, new.appendingPathComponent("Mina.sqlite").path)
        XCTAssertEqual(try names(stack), ["First"])
    }

    func testBrokenCurrentStoreCannotRedirectWritesToTheOldLog() throws {
        let (old, new) = try trial()
        try seed(old, "First")
        let source = old.appendingPathComponent("Mina.sqlite")
        let target = new.appendingPathComponent("Mina.sqlite")
        let original = try Data(contentsOf: source), damaged = Data("broken".utf8)
        try damaged.write(to: target)
        let stack = PersistenceController(cloud: false, folder: new, legacyFolder: old)
        XCTAssertNil(stack.privateStore)
        XCTAssertNotNil(stack.loadError)
        XCTAssertEqual(try Data(contentsOf: source), original)
        XCTAssertEqual(try Data(contentsOf: target), damaged)
        XCTAssertTrue(stack.recoveryFiles(old: true).contains(source))
        XCTAssertTrue(stack.recoveryFiles(old: false).contains(target))
    }

    func testRecoveryIncludesExternalPhotos() throws {
        let (old, new) = try trial()
        let stack = PersistenceController(cloud: false, folder: old)
        let photo = Data(repeating: 42, count: 1_500_000)
        let entry = LogEntry(context: stack.container.viewContext)
        entry.photo = photo
        stack.container.viewContext.assign(entry, to: try XCTUnwrap(stack.privateStore))
        try stack.container.viewContext.save()
        try close(stack)
        try seed(new, "Current")
        let after = PersistenceController(cloud: false, folder: new, legacyFolder: old)
        let folder = try XCTUnwrap(after.recoveryFiles(old: true).first { $0.lastPathComponent == ".Mina_SUPPORT" })
        let pictures = try FileManager.default.contentsOfDirectory(at: folder.appendingPathComponent("_EXTERNAL_DATA"),
                                                                 includingPropertiesForKeys: nil)
        XCTAssertTrue(try pictures.contains { try Data(contentsOf: $0) == photo })
    }

    func testMissingOrTruncatedPhotoStopsTheMove() throws {
        try checkTwoPhotoLogs(on: FileManager.default.temporaryDirectory, nearlyFull: false)
    }

    /// On a dedicated test volume the caller also leaves just enough space to keep logging.
    func checkTwoPhotoLogs(on volume: URL, nearlyFull: Bool) throws {
        let files = FileManager.default
        let root = volume.appendingPathComponent(UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let old = root.appendingPathComponent("old"), new = root.appendingPathComponent("new")
        for folder in [old, new] { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        let before = PersistenceController(cloud: false, folder: old)
        let pictures = [Data(repeating: 17, count: 4_600_000), Data(repeating: 23, count: 4_600_001)]
        for (i, store) in [before.privateStore, before.sharedStore].enumerated() {
            let entry = LogEntry(context: before.container.viewContext)
            entry.photo = pictures[i]
            before.container.viewContext.assign(entry, to: try XCTUnwrap(store))
        }
        try before.container.viewContext.save()
        try close(before)
        let filler = root.appendingPathComponent("filler")
        if nearlyFull {
            func freeSpace() throws -> Int {
                let disk = try files.attributesOfFileSystem(forPath: root.path)
                return try XCTUnwrap(disk[.systemFreeSize] as? NSNumber).intValue
            }
            guard (10_000_000...220_000_000).contains(try freeSpace()) else { return XCTFail("Expected a small test volume") }
            // APFS also needs space for its bookkeeping. Measure after each write.
            try Data().write(to: filler)
            let handle = try FileHandle(forWritingTo: filler)
            defer { try? handle.close() }
            for _ in 0..<220 {
                let spare = try freeSpace()
                if spare <= 6_300_000 { break }
                try handle.write(contentsOf: Data(repeating: 1, count: min(4_000_000, spare - 6_100_000)))
                try handle.synchronize()
            }
            XCTAssertEqual(try freeSpace(), 6_000_000, accuracy: 500_000)
        }
        var touched: [String] = []
        let during = PersistenceController(cloud: false, folder: new, legacyFolder: old) { name, step in
            if nearlyFull { return XCTFail("Started a move on a full volume") }
            let shared = name == "Mina-shared.sqlite"
            guard step == (shared ? .installed : .copied) else { return }
            let dir = shared ? new : new.appendingPathComponent(".moving-\(name)")
            let folder = dir.appendingPathComponent(shared ? ".Mina-shared_SUPPORT" : ".Mina_SUPPORT")
            let urls = try files.contentsOfDirectory(at: folder.appendingPathComponent("_EXTERNAL_DATA"),
                                                     includingPropertiesForKeys: nil)
            let photo = try XCTUnwrap(urls.first)
            if shared { try Data([0]).write(to: photo) } else { try files.removeItem(at: photo) }
            touched.append(name)
        }
        if !nearlyFull { XCTAssertEqual(touched, ["Mina.sqlite", "Mina-shared.sqlite"]) }
        func check(_ stack: PersistenceController, in folder: URL) throws {
            XCTAssertNil(stack.loadError)
            let entries = try stack.container.viewContext.fetch(LogEntry.request())
            XCTAssertEqual(entries.count, 2)
            for (i, store) in [stack.privateStore, stack.sharedStore].enumerated() {
                let opened = try XCTUnwrap(store)
                XCTAssertEqual(opened.url?.deletingLastPathComponent().path, folder.path)
                let entry = try XCTUnwrap(entries.first { $0.objectID.persistentStore === opened })
                XCTAssertTrue(entry.photo == pictures[i])
            }
        }
        try check(during, in: old)
        try add("Another", to: during)
        try close(during)
        if nearlyFull { try files.removeItem(at: filler) }
        let after = PersistenceController(cloud: false, folder: new, legacyFolder: old)
        try check(after, in: new)
        XCTAssertEqual(try names(after), ["Another"])
        try close(after)
    }
}
