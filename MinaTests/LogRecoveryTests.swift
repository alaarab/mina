import CloudKit
import CoreData
import XCTest
@testable import Mina

final class LogRecoveryTests: XCTestCase {
    /// Writes here must not schedule real notifications in the host app.
    override func setUp() {
        super.setUp()
        let logged = Logbook.anyEntryLogged, feed = Logbook.feedLogged, timer = Logbook.timerChanged
        addTeardownBlock {
            Logbook.anyEntryLogged = logged
            Logbook.feedLogged = feed
            Logbook.timerChanged = timer
        }
        Logbook.anyEntryLogged = nil
        Logbook.feedLogged = nil
        Logbook.timerChanged = nil
    }

    func testMissingSharedStoreDoesNotRedirectWritesToPrivateLog() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let shared = directory.appendingPathComponent("Mina-shared.sqlite")
        try FileManager.default.createDirectory(at: shared, withIntermediateDirectories: false)
        let stack = PersistenceController(cloud: false, storeDirectory: directory)
        XCTAssertNotNil(stack.loadError)
        XCTAssertNotNil(stack.privateStore)
        let context = stack.container.viewContext
        let sibling = Baby(context: context)
        sibling.id = UUID()
        try context.save()
        let log = Logbook(persistence: stack)
        let previous = Prefs.selectedBabyID
        defer { Prefs.selectedBabyID = previous }
        Prefs.selectedBabyID = UUID()
        XCTAssertNil(log.currentBaby(in: context))
        XCTAssertNil(stack.preferredBaby(from: [sibling]))
        XCTAssertThrowsError(try log.add(EntryDraft(kind: .note), to: sibling, in: context))
        XCTAssertFalse(context.hasChanges)
    }

    func testFailedWritesLeaveNoPendingEntriesAndRetryPersistsOnce() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("log.sqlite")
        let coordinator = FailingCoordinator(managedObjectModel: MinaModel.model)
        let store = try coordinator.addPersistentStore(type: .sqlite, at: url)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        let baby = Baby(context: context)
        baby.id = UUID()
        baby.name = "Test"
        try context.save()

        let source = PersistenceController(inMemory: true)
        let log = Logbook(persistence: source)
        let other = source.container.viewContext
        let original = try log.createBaby(name: "Test", birthDate: .now, in: other)
        try log.add(EntryDraft(kind: .note), to: original, in: other)
        let data = try Backup.exportData(baby: original, in: other)
        coordinator.failSaves = true
        XCTAssertThrowsError(try Backup.importData(data, into: baby, in: context))
        XCTAssertThrowsError(try log.add(EntryDraft(kind: .bottle), to: baby, in: context))
        XCTAssertFalse(context.hasChanges)
        XCTAssertNil(baby.birthDate)
        coordinator.failSaves = false
        baby.onDutyName = "Saved separately"
        try context.save()
        XCTAssertEqual(try context.count(for: LogEntry.request()), 0)
        XCTAssertEqual(try Backup.importData(data, into: baby, in: context), 1)
        context.reset()
        try coordinator.remove(store)
        let reopened = try coordinator.addPersistentStore(type: .sqlite, at: url)
        XCTAssertEqual(try context.fetch(LogEntry.request()).map(\.kind), [.note])
        XCTAssertNotNil(try context.fetch(Baby.request()).first?.birthDate)
        context.reset()
        try coordinator.remove(reopened)
    }

    private final class FailingCoordinator: NSPersistentStoreCoordinator, @unchecked Sendable {
        var failSaves = false
        var failFetch = false
        var failDeletes = false

        override func execute(_ request: NSPersistentStoreRequest, with context: NSManagedObjectContext) throws -> Any {
            if failFetch, request is NSFetchRequest<LogEntry> { throw CocoaError(.fileReadUnknown) }
            if let save = request as? NSSaveChangesRequest,
               failSaves || (failDeletes && save.deletedObjects?.isEmpty == false) {
                throw CocoaError(.fileWriteOutOfSpace)
            }
            return try super.execute(request, with: context)
        }
    }

    func testHistoryCheckpointOnlyAdvancesAfterRecoveryAndReconciliation() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stack = PersistenceController(cloud: false, storeDirectory: directory)
        let context = stack.container.viewContext
        context.transactionAuthor = "partner"
        let baby = Baby(context: context)
        baby.name = "Test"
        try context.save()
        let coordinator = stack.container.persistentStoreCoordinator
        let boundary = try XCTUnwrap(coordinator.currentPersistentHistoryToken(fromStores: nil))
        var resets = 0
        func current() -> NSPersistentHistoryToken? { resets += 1; return boundary }
        XCTAssertThrowsError(try PartnerAlerts.consumeHistory(read: { throw CocoaError(.fileReadUnknown) },
            current: current, apply: { _, _ in XCTFail("Cannot process unread history") }))
        XCTAssertEqual(resets, 0)
        let request = NSPersistentHistoryChangeRequest.fetchHistory(after: nil as NSPersistentHistoryToken?)
        let result = try XCTUnwrap(context.execute(request) as? NSPersistentHistoryResult)
        let transactions = try XCTUnwrap(result.result as? [NSPersistentHistoryTransaction])
        XCTAssertThrowsError(try PartnerAlerts.consumeHistory(read: { transactions }, current: current, apply: { _, _ in
            throw CocoaError(.fileReadUnknown)
        }))
        XCTAssertEqual(resets, 0)
        var refreshed = false
        let token = try PartnerAlerts.consumeHistory(read: {
            throw NSError(domain: NSCocoaErrorDomain, code: NSPersistentHistoryTokenExpiredError)
        }, current: current, apply: { batch, expired in
            XCTAssertTrue(batch.isEmpty)
            refreshed = expired
        })
        XCTAssertTrue(refreshed)
        XCTAssertEqual(resets, 1)
        // The last retry starts over whatever the error was.
        _ = try PartnerAlerts.consumeHistory(restart: true, read: { throw CocoaError(.fileReadUnknown) },
                                             current: { boundary }, apply: { _, expired in XCTAssertTrue(expired) })
        XCTAssertEqual(resets, 1)
        XCTAssertEqual(token, boundary)
    }

    func testSubscriptionCleanupRetriesOfflineAndStopsAfterDeletionOrMissingItem() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = "partner.cloudSubscription.v1"
        defaults.set(true, forKey: key)
        await PartnerAlerts.removeLegacySubscription(defaults: defaults) {
            throw NSError(domain: CKErrorDomain, code: CKError.Code.networkUnavailable.rawValue)
        }
        XCTAssertTrue(defaults.bool(forKey: key))
        await PartnerAlerts.removeLegacySubscription(defaults: defaults) {}
        XCTAssertFalse(defaults.bool(forKey: key))
        await PartnerAlerts.removeLegacySubscription(defaults: defaults) { XCTFail("Already removed") }
        defaults.set(true, forKey: key)
        await PartnerAlerts.removeLegacySubscription(defaults: defaults) {
            throw NSError(domain: CKErrorDomain, code: CKError.Code.unknownItem.rawValue)
        }
        XCTAssertFalse(defaults.bool(forKey: key))
    }

    func testFailedMergeFetchAndFailedSourceRemovalAreRetryableAfterReopen() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let coordinator = FailingCoordinator(managedObjectModel: MinaModel.model)
        let localURL = root.appendingPathComponent("private.sqlite")
        let targetURL = root.appendingPathComponent("shared.sqlite")
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        let localStore = try coordinator.addPersistentStore(type: .sqlite, at: localURL)
        let targetStore = try coordinator.addPersistentStore(type: .sqlite, at: targetURL)
        func reopen() throws {
            context.reset()
            for store in coordinator.persistentStores { try coordinator.remove(store) }
            _ = try coordinator.addPersistentStore(type: .sqlite, at: localURL)
            _ = try coordinator.addPersistentStore(type: .sqlite, at: targetURL)
        }
        let log = Logbook(persistence: PersistenceController(inMemory: true))
        let local = Baby(context: context)
        context.assign(local, to: localStore)
        local.name = "Local"
        local.id = UUID()
        let target = Baby(context: context)
        context.assign(target, to: targetStore)
        target.name = "Shared"
        target.id = UUID()
        try context.save()
        try log.add(EntryDraft(kind: .note), to: local, in: context, save: false)
        try context.save()

        coordinator.failFetch = true
        XCTAssertThrowsError(try log.merge(local, into: target, in: context))
        coordinator.failFetch = false
        XCTAssertFalse(context.hasChanges)
        XCTAssertEqual(try context.count(for: Baby.request()), 2)
        coordinator.failDeletes = true
        XCTAssertThrowsError(try log.merge(local, into: target, in: context))
        coordinator.failDeletes = false
        try reopen()
        XCTAssertEqual(try context.count(for: LogEntry.request()), 2)
        let babies = try context.fetch(Baby.request())
        let source = try XCTUnwrap(babies.first { $0.name == "Local" })
        let saved = try XCTUnwrap(babies.first { $0.name == "Shared" })
        XCTAssertEqual(try log.merge(source, into: saved, in: context), 0)
        try reopen()
        XCTAssertEqual(try context.count(for: Baby.request()), 1)
        XCTAssertEqual(try context.fetch(LogEntry.request()).map { $0.baby?.name }, ["Shared"])
        context.reset()
        for store in coordinator.persistentStores { try coordinator.remove(store) }
    }

    func testUnknownKindSurvivesBackupRestoreAndMerge() throws {
        let stack = PersistenceController(inMemory: true)
        let log = Logbook(persistence: stack)
        let context = stack.container.viewContext
        let original = try log.createBaby(name: "Test", birthDate: .now, in: context)
        let entry = try log.add(EntryDraft(kind: .note), to: original, in: context, save: false)
        entry.kindRaw = "future-entry"
        entry.label = "Original metadata"
        try context.save()
        let local = try log.createBaby(name: "Test", birthDate: .now, in: context)
        let shared = try log.createBaby(name: "Test", birthDate: .now, in: context)
        let data = try Backup.exportData(baby: original, in: context)
        XCTAssertEqual(try Backup.importData(data, into: local, in: context), 1)
        XCTAssertEqual(try log.merge(local, into: shared, in: context), 1)
        let exported = try XCTUnwrap(Backup.makeFile(baby: shared, in: context).entries.first)
        XCTAssertEqual(exported.kind, "future-entry")
        XCTAssertEqual(exported.label, "Original metadata")
    }

    func testMergeAcceptsAnEntryRestoredFromTheSameLog() throws {
        let stack = PersistenceController(inMemory: true)
        let log = Logbook(persistence: stack)
        let context = stack.container.viewContext
        let shared = try log.createBaby(name: "Test", birthDate: .now, in: context)
        let local = try log.createBaby(name: "Test", birthDate: .now, in: context)
        // Backups keep whole seconds, so the restored start differs slightly.
        try log.add(EntryDraft(kind: .bottle, startedAt: Date(timeIntervalSince1970: 1_780_000_000.6)), to: shared, in: context)
        XCTAssertEqual(try Backup.importData(Backup.exportData(baby: shared, in: context), into: local, in: context), 1)
        try log.add(EntryDraft(kind: .note), to: local, in: context)
        XCTAssertEqual(try log.merge(local, into: shared, in: context), 1)
        XCTAssertEqual(try context.count(for: LogEntry.request()), 2)
    }
}
