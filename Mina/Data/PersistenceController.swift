import CloudKit
import Combine
import CoreData
import Foundation
import SQLite3
import UIKit

/// One Core Data stack mirrored to CloudKit. The private store holds the baby
/// you created; the shared store holds a baby your partner shared with you.
/// Both phones end up editing the same CloudKit zone, which is what makes the
/// log identical on each.
///
/// The SQLite files live in the App Group so widgets can read and write them.
/// Widgets open the same files without CloudKit; the app notices their writes
/// through persistent history and exports them on its next run.
///
/// Unchecked: Core Data confines the work to its contexts, and what can change here
/// (the stores, `loadError`) is written in `init`, and after that only on the main
/// thread, for as long as some of the log is still locked.
final class PersistenceController: ObservableObject, @unchecked Sendable {
    static let cloudContainerIdentifier = "iCloud.com.alaarab.mina"
    static var isExtension: Bool { Bundle.main.bundleURL.pathExtension == "appex" }
    static let shared = PersistenceController(cloud: !isExtension && Prefs.freshInstall == nil, folder: Prefs.freshInstall)

    static let appAuthor = "mina"
    static let widgetAuthor = "mina-widget"

    let container: NSPersistentCloudKitContainer
    let inMemory: Bool
    let cloud: Bool
    private(set) var privateStore: NSPersistentStore?
    private(set) var sharedStore: NSPersistentStore?
    /// Why some of the log couldn't be opened. Cleared once all of it is open.
    @Published private(set) var loadError: Error?
    /// The private store's file, then the shared one's.
    private let files: [URL]
    private var needsLegacyMove = false
    private var retries: [NSObjectProtocol] = []

    var author: String { Self.isExtension ? Self.widgetAuthor : Self.appAuthor }

    /// `folder` is for tests that need real files.
    init(inMemory: Bool = false, cloud: Bool = true, folder: URL? = nil) {
        self.inMemory = inMemory
        self.cloud = cloud && !inMemory
        if inMemory {
            files = [URL(fileURLWithPath: "/dev/null")]
        } else {
            let directory = folder ?? Self.storeDirectory()
            files = ["Mina.sqlite", "Mina-shared.sqlite"].map { directory.appendingPathComponent($0) }
            needsLegacyMove = folder == nil
        }
        container = NSPersistentCloudKitContainer(name: "Mina", managedObjectModel: MinaModel.model)
        container.persistentStoreDescriptions = files.map(describe)
        loadStores()

        container.viewContext.automaticallyMergesChangesFromParent = true
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        container.viewContext.transactionAuthor = author

        guard loadError != nil else { return }
        for name in [UIApplication.protectedDataDidBecomeAvailableNotification, UIApplication.didBecomeActiveNotification] {
            retries.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.openMissingStores()
            })
        }
    }

    // MARK: Opening the log

    private func describe(_ file: URL) -> NSPersistentStoreDescription {
        let description = NSPersistentStoreDescription(url: file)
        if cloud {
            let options = NSPersistentCloudKitContainerOptions(containerIdentifier: Self.cloudContainerIdentifier)
            options.databaseScope = file == files[0] ? .private : .shared
            description.cloudKitContainerOptions = options
        }
        description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        description.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
        // Encrypted while the phone has not been unlocked since boot, readable
        // after that. Stronger protection would break the two things that have
        // to keep working with the phone locked: CloudKit importing the
        // partner's entries in the background, and widget timeline reloads.
        if !inMemory {
            description.setOption(FileProtectionType.completeUntilFirstUserAuthentication.rawValue as NSString,
                                  forKey: NSPersistentStoreFileProtectionKey)
        }
        return description
    }

    /// Opens what `persistentStoreDescriptions` names.
    private func loadStores() {
        if needsLegacyMove {
            do {
                try Self.moveLegacyStores(into: files[0].deletingLastPathComponent())
            } catch {
                // An unlock or foreground retry must finish the move too.
                loadError = error
                return
            }
            needsLegacyMove = false
            let isNew = !FileManager.default.fileExists(atPath: files[0].path)
            Prefs.startUnits(newInstall: isNew)
            // A log this parent has already may come down from iCloud: see `OwnLog`.
            if isNew { Prefs.defaults.set(true, forKey: Prefs.ownLogArrivingKey) }
        }
        var errors: [Error] = []
        container.loadPersistentStores { _, error in
            if let error { errors.append(error) }
        }
        let coordinator = container.persistentStoreCoordinator
        // Without a file there is one store, and nothing else to know it by.
        privateStore = inMemory ? coordinator.persistentStores.first : coordinator.persistentStore(for: files[0])
        if files.count > 1 { sharedStore = coordinator.persistentStore(for: files[1]) }
        loadError = errors.first
    }

    /// Tries again what didn't open. Something can launch Mina after a restart
    /// before the first unlock, when the files can't be read, and that same
    /// process is still running when a parent opens the app. Call it on the
    /// main thread. A store that is open is left alone.
    func openMissingStores() {
        let missing = files.filter { container.persistentStoreCoordinator.persistentStore(for: $0) == nil }
        guard loadError != nil, !missing.isEmpty else { return }
        container.persistentStoreDescriptions = missing.map(describe)
        loadStores()
        container.persistentStoreDescriptions = files.map(describe)
        guard loadError == nil else { return }
        retries.forEach { NotificationCenter.default.removeObserver($0) }
        retries = []
    }

    // MARK: Locations

    static func storeDirectory() -> URL {
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: Prefs.appGroup) {
            let directory = group.appendingPathComponent("Mina", isDirectory: true)
            try? FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
            )
            // The directory may predate this attribute, and App Group containers
            // do not inherit the app container's default class.
            try? FileManager.default.setAttributes(
                [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                ofItemAtPath: directory.path
            )
            return directory
        }
        return NSPersistentContainer.defaultDirectoryURL()
    }

    enum MoveStep: CaseIterable {
        case staging, copied, ready, installed, verified, cleaned, retired, finished
    }

    private struct MoveError: LocalizedError {
        var errorDescription: String? { "Couldn’t verify the move of the old log." }
    }

    /// Only the app sees the old container. Until it has finished, a widget
    /// must neither create a blank log nor open one halfway through a move.
    static func moveLegacyStores(
        from legacy: URL = NSPersistentContainer.defaultDirectoryURL(), into directory: URL,
        after: (String, MoveStep) throws -> Void = { _, _ in }
    ) throws {
        guard legacy.standardizedFileURL != directory.standardizedFileURL else { return }
        let files = FileManager.default
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: MinaModel.model)
        func exists(_ url: URL) -> Bool { files.fileExists(atPath: url.path) }
        func identity(_ url: URL) throws -> String {
            let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(type: .sqlite, at: url)
            guard let uuid = metadata[NSStoreUUIDKey] as? String else { throw MoveError() }
            return uuid
        }
        for name in ["Mina.sqlite", "Mina-shared.sqlite"] {
            let source = legacy.appendingPathComponent(name)
            let target = directory.appendingPathComponent(name)
            let staging = directory.appendingPathComponent(".moving-\(name)", isDirectory: true)
            let staged = staging.appendingPathComponent(name)
            let ready = staging.appendingPathComponent("ready")
            let verified = directory.appendingPathComponent(".verified-\(name)")
            if isExtension {
                guard exists(target), !exists(staging), !exists(verified) else { throw MoveError() }
                continue
            }

            if exists(verified) {
                // Retirement may already have removed part or all of the source.
                let expected = try String(contentsOf: verified, encoding: .utf8)
                guard try identity(target) == expected, foldJournal(of: target) else { throw MoveError() }
            } else {
                guard exists(source) else {
                    // Never open a bare database left behind by an older partial move.
                    if exists(staging) || files.fileExists(atPath: source.path + "-wal") { throw MoveError() }
                    continue
                }
                let expected = try identity(source)
                if !exists(ready) {
                    // Only a verified stage gives us permission to replace a partial install.
                    guard !exists(target) else { throw MoveError() }
                    if exists(staging) { try files.removeItem(at: staging) }
                    try files.createDirectory(at: staging, withIntermediateDirectories: true)
                    try after(name, .staging)
                    try coordinator.replacePersistentStore(at: staged, withPersistentStoreFrom: source, type: .sqlite)
                    try after(name, .copied)
                    guard foldJournal(of: staged), try identity(staged) == expected else { throw MoveError() }
                    try expected.write(to: ready, atomically: true, encoding: .utf8)
                    try after(name, .ready)
                }
                guard try String(contentsOf: ready, encoding: .utf8) == expected,
                      try identity(staged) == expected else { throw MoveError() }
                try coordinator.replacePersistentStore(at: target, withPersistentStoreFrom: staged, type: .sqlite)
                try after(name, .installed)
                guard try identity(target) == expected, foldJournal(of: target) else { throw MoveError() }
                try files.moveItem(at: ready, to: verified)
                try after(name, .verified)
            }

            // A successful truncate can still leave an empty journal on disk.
            let journal = directory.appendingPathComponent(name + "-wal")
            if exists(journal) {
                guard try journal.resourceValues(forKeys: [.fileSizeKey]).fileSize == 0 else { throw MoveError() }
                try files.removeItem(at: journal)
            }
            if exists(staging) { try files.removeItem(at: staging) }
            try after(name, .cleaned)
            // A stop during retirement can leave any subset of the old files.
            for suffix in ["", "-wal", "-shm"] {
                let old = legacy.appendingPathComponent(name + suffix)
                if exists(old) { try files.removeItem(at: old) }
            }
            try after(name, .retired)
            try files.removeItem(at: verified)
            try after(name, .finished)
        }
    }

    /// Whether everything in the journal is now in the file itself.
    private static func foldJournal(of store: URL) -> Bool {
        var database: OpaquePointer?
        defer { sqlite3_close(database) }
        guard sqlite3_open_v2(store.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
              // SQLite only looks for a journal once something is read.
              sqlite3_exec(database, "SELECT COUNT(*) FROM sqlite_master", nil, nil, nil) == SQLITE_OK
        else { return false }
        return sqlite3_wal_checkpoint_v2(database, nil, SQLITE_CHECKPOINT_TRUNCATE, nil, nil) == SQLITE_OK
    }

    // MARK: Helpers

    func newBackgroundContext() -> NSManagedObjectContext {
        let context = container.newBackgroundContext()
        context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        context.transactionAuthor = author
        return context
    }

    func isShared(_ object: NSManagedObject) -> Bool {
        guard let sharedStore else { return false }
        return object.objectID.persistentStore == sharedStore
    }

    /// Only when the share itself says so. Core Data also answers "can't
    /// update" while it hasn't heard yet, and then a feed at 3 AM has to go in.
    func isViewOnly(_ baby: Baby) -> Bool {
        guard isShared(baby), !container.canUpdateRecord(forManagedObjectWith: baby.objectID) else { return false }
        let share = (try? container.fetchShares(matching: [baby.objectID]))?[baby.objectID]
        return share?.currentUserParticipant?.permission == .readOnly
    }

    /// A baby someone shared with you wins over one you created locally, so
    /// accepting an invite switches the whole app to the shared log.
    func preferredBaby(from babies: [Baby]) -> Baby? { Self.preferred(babies, isShared: isShared) }

    /// With none picked it stays with the one it was showing. A second baby
    /// added on one phone also arrives on the same parent's iPad, and by name
    /// Ada would have taken Mina's place there, in its widgets as well.
    static func preferred(_ babies: [Baby], isShared: (Baby) -> Bool) -> Baby? {
        if let selected = Prefs.selectedBabyID, let chosen = babies.first(where: { $0.id == selected }) { return chosen }
        let shared = babies.filter(isShared), candidates = shared.isEmpty ? babies : shared
        guard let shown = Prefs.shownBabyID else { return candidates.first }
        return candidates.first { $0.id == shown } ?? candidates.first
    }
}
