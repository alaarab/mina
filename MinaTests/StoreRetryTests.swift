import CoreData
import UIKit
import XCTest
@testable import Mina

/// Launched before the first unlock after a restart, Mina can't read its own
/// files. The process lives on, so it has to try again.
final class StoreRetryTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func close(_ persistence: PersistenceController) throws {
        let coordinator = persistence.container.persistentStoreCoordinator
        for store in coordinator.persistentStores { try coordinator.remove(store) }
    }

    /// No permission to read the file is as close to a locked phone as a test gets.
    private func setReadable(_ readable: Bool, _ name: String) throws {
        try FileManager.default.setAttributes([.posixPermissions: readable ? 0o644 : 0], ofItemAtPath: folder.appendingPathComponent(name).path)
    }

    @MainActor
    func testUnnamedUndoNeedsBothLogs() throws {
        let before = PersistenceController(cloud: false, folder: folder)
        let logbook = Logbook(persistence: before), context = before.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
        let id = try XCTUnwrap(baby.id)
        try logbook.add(EntryDraft(kind: .bottle), to: baby, in: context)
        try close(before)
        try setReadable(false, "Mina-shared.sqlite")
        let persistence = PersistenceController(cloud: false, folder: folder)
        defer { try? close(persistence) }
        XCTAssertNotNil(persistence.privateStore)
        XCTAssertThrowsError(try UndoLastEntryIntent.openLogs(persistence)) { XCTAssertTrue($0 is LogNotOpenError) }
        try setReadable(true, "Mina-shared.sqlite")
        try UndoLastEntryIntent.openLogs(persistence)
        XCTAssertNotNil(persistence.sharedStore)
        XCTAssertEqual(try persistence.container.viewContext.fetch(LogEntry.request()).count, 1)
        XCTAssertEqual(UndoLastEntryIntent.lastLoggedBabyID(in: persistence.container.viewContext), id)
    }

    func testALockedLogOpensOnceThePhoneIsUnlocked() throws {
        let before = PersistenceController(cloud: false, folder: folder)
        XCTAssertNil(before.loadError)
        try Logbook(persistence: before).createBaby(name: "Mina", birthDate: .now, in: before.container.viewContext)
        try close(before)

        try setReadable(false, "Mina.sqlite")
        let persistence = PersistenceController(cloud: false, folder: folder)
        defer { try? close(persistence) }
        let logbook = Logbook(persistence: persistence), context = persistence.container.viewContext
        XCTAssertNotNil(persistence.loadError)
        XCTAssertNil(persistence.privateStore)
        let shared = try XCTUnwrap(persistence.sharedStore, "one that can't be opened doesn't stop the other")

        persistence.openMissingStores()
        XCTAssertNotNil(persistence.loadError, "still locked")

        try setReadable(true, "Mina.sqlite")
        NotificationCenter.default.post(name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
        RunLoop.main.run(until: .now + 0.2)
        XCTAssertNil(persistence.loadError)
        XCTAssertTrue(persistence.sharedStore === shared, "left alone")
        XCTAssertEqual(persistence.container.persistentStoreCoordinator.persistentStores.count, 2)
        XCTAssertEqual(persistence.container.persistentStoreDescriptions.count, 2)

        let baby = try XCTUnwrap(logbook.currentBaby(in: context))
        XCTAssertEqual(baby.displayName, "Mina")
        try logbook.add(EntryDraft(kind: .bottle), to: baby, in: context)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 1)
    }
}
