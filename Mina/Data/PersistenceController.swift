import CloudKit
import Combine
import CoreData
import Darwin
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
    private let targets: [URL]
    private var files: [URL]
    private let legacy: URL?
    private let afterMoveStep: (String, MoveStep) throws -> Void
    private var retries: [NSObjectProtocol] = []

    var author: String { Self.isExtension ? Self.widgetAuthor : Self.appAuthor }

    /// `folder` is for tests that need real files.
    init(inMemory: Bool = false, cloud: Bool = true, folder: URL? = nil, legacyFolder: URL? = nil,
         afterMoveStep: @escaping (String, MoveStep) throws -> Void = { _, _ in }) {
        self.afterMoveStep = afterMoveStep
        self.inMemory = inMemory
        self.cloud = cloud && !inMemory
        if inMemory {
            targets = [URL(fileURLWithPath: "/dev/null")]
            legacy = nil
        } else {
            let directory = folder ?? Self.storeDirectory()
            targets = ["Mina.sqlite", "Mina-shared.sqlite"].map { directory.appendingPathComponent($0) }
            legacy = folder == nil ? NSPersistentContainer.defaultDirectoryURL() : legacyFolder
        }
        files = targets
        container = NSPersistentCloudKitContainer(name: "Mina", managedObjectModel: MinaModel.model)
        loadStores(firstLaunch: folder == nil && !inMemory)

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

    /// Only open files whose own move is complete. A retry leaves open logs alone.
    private func loadStores(firstLaunch: Bool = false) {
        let coordinator = container.persistentStoreCoordinator
        var errors: [Error] = []
        var opening: [NSPersistentStoreDescription] = []
        let room = legacy.map { Self.roomToMove(from: $0, targets: targets) } ?? true
        for i in targets.indices where coordinator.persistentStore(for: files[i]) == nil {
            let target = targets[i]
            let name = target.lastPathComponent
            files[i] = target
            if let legacy {
                let directory = target.deletingLastPathComponent()
                do {
                    try Self.moveLegacyStores(from: legacy, into: directory, names: [name], room: room, after: afterMoveStep)
                } catch {
                    // A failed move never decides which log to open. Before
                    // verification the original owns all writes. Afterwards
                    // only cleanup remains, even if it takes another launch.
                    guard !Self.isExtension,
                          let active = Self.activeLog(from: legacy, target: target) else {
                        errors.append(error)
                        continue
                    }
                    files[i] = active
                }
            }
            if firstLaunch && i == 0 {
                let isNew = !FileManager.default.fileExists(atPath: files[0].path)
                Prefs.startUnits(newInstall: isNew)
                if isNew { Prefs.defaults.set(true, forKey: Prefs.ownLogArrivingKey) }
            }
            opening.append(describe(files[i]))
        }
        func open(_ descriptions: [NSPersistentStoreDescription], retry: Bool) {
            guard !descriptions.isEmpty else { return }
            var again: [NSPersistentStoreDescription] = []
            container.persistentStoreDescriptions = descriptions
            container.loadPersistentStores { description, error in
                guard let error else { return }
                // Space can run out during the move despite the initial check.
                // Discard only temporary copies, keeping the directory that
                // distinguishes a partial installation from an unrelated log.
                if retry, let url = description.url, let i = self.files.firstIndex(of: url),
                   url != self.targets[i] {
                    try? Self.clearStage(for: self.targets[i])
                    again.append(description)
                } else { errors.append(error) }
            }
            if !again.isEmpty { open(again, retry: false) }
        }
        open(opening, retry: true)
        container.persistentStoreDescriptions = files.map(describe)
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
        loadStores()
        guard loadError == nil else { return }
        retries.forEach { NotificationCenter.default.removeObserver($0) }
        retries = []
    }

    private static func activeLog(from legacy: URL, target: URL) -> URL? {
        let directory = target.deletingLastPathComponent(), name = target.lastPathComponent
        let source = legacy.appendingPathComponent(name)
        func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
        if exists(directory.appendingPathComponent(".verified-\(name)")) {
            return exists(target) ? target : nil
        }
        if !exists(directory.appendingPathComponent(".moving-\(name)")), exists(target) {
            return target
        }
        return exists(source) ? source : nil
    }

    private static func support(_ file: URL) -> URL {
        let stem = file.deletingPathExtension().lastPathComponent
        return file.deletingLastPathComponent().appendingPathComponent(".\(stem)_SUPPORT", isDirectory: true)
    }

    /// Budget for both copies of both logs, leaving room to open and write.
    private static func roomToMove(from legacy: URL, targets: [URL]) -> Bool {
        guard !isExtension, let directory = targets.first?.deletingLastPathComponent() else { return false }
        let files = FileManager.default
        do {
            var bytes = 0
            for target in targets {
                let source = legacy.appendingPathComponent(target.lastPathComponent)
                guard files.fileExists(atPath: source.path), activeLog(from: legacy, target: target) == source else { continue }
                for suffix in ["", "-wal", "-shm"] {
                    let url = URL(fileURLWithPath: source.path + suffix)
                    if files.fileExists(atPath: url.path) { bytes += try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 }
                }
                bytes += try photos(source, read: false).values.reduce(0, +)
            }
            if bytes == 0 { return true }
            let disk = try files.attributesOfFileSystem(forPath: directory.path)
            return ((disk[.systemFreeSize] as? NSNumber)?.intValue ?? 0) >= bytes * 2 + 50_000_000
        } catch { return false }
    }

    private static func photos(_ file: URL, read: Bool = true) throws -> [String: Int] {
        let folder = support(file).appendingPathComponent("_EXTERNAL_DATA")
        var result: [String: Int] = [:]
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        } catch CocoaError.fileReadNoSuchFile { return [:] }
        for url in urls {
            guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { throw MoveError() }
            if read, try Data(contentsOf: url, options: .uncached).count != size { throw MoveError() }
            result[url.lastPathComponent] = size
        }
        return result
    }

    private static func clearStage(for target: URL) throws {
        let folder = target.deletingLastPathComponent().appendingPathComponent(".moving-\(target.lastPathComponent)")
        for item in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            try FileManager.default.removeItem(at: item)
        }
    }

    /// Never share a database that's still being written. Keep old and current files separate.
    func recoveryFiles(old: Bool) -> [URL] {
        guard !inMemory else { return [] }
        var result: [URL] = []
        for target in targets {
            var file = target
            if old {
                guard let legacy, legacy.standardizedFileURL != target.deletingLastPathComponent().standardizedFileURL else { continue }
                file = legacy.appendingPathComponent(target.lastPathComponent)
            }
            guard container.persistentStoreCoordinator.persistentStore(for: file) == nil else { continue }
            let photos = Self.support(file)
            if FileManager.default.fileExists(atPath: photos.path) { result.append(photos) }
            let journal = URL(fileURLWithPath: file.path + "-wal")
            guard FileManager.default.fileExists(atPath: file.path) ||
                (try? journal.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 > 0 else { continue }
            for suffix in ["", "-wal", "-shm"] {
                let url = URL(fileURLWithPath: file.path + suffix)
                if FileManager.default.fileExists(atPath: url.path) { result.append(url) }
            }
        }
        return result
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
        case staging, copied, ready, installed, synced, verified, cleaned, retired, finished
    }

    private struct MoveError: LocalizedError {
        var errorDescription: String? { "Couldn’t verify the move of the old log." }
    }

    /// Only the app sees the old container. Until it has finished, a widget
    /// must neither create a blank log nor open one halfway through a move.
    static func moveLegacyStores(
        from legacy: URL = NSPersistentContainer.defaultDirectoryURL(), into directory: URL,
        names: [String] = ["Mina.sqlite", "Mina-shared.sqlite"],
        room: Bool = true, after: (String, MoveStep) throws -> Void = { _, _ in }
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
        for name in names {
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
                // Older versions could leave an empty or detached journal, or
                // even both stores. Keep the current log and leave old files alone.
                if exists(target), !exists(staging) {
                    if exists(source) { _ = try identity(target) }
                    continue
                }
                guard exists(source) else {
                    guard !exists(staging) else { throw MoveError() }
                    let journal = legacy.appendingPathComponent(name + "-wal")
                    if exists(journal), try journal.resourceValues(forKeys: [.fileSizeKey]).fileSize != 0 {
                        throw MoveError()
                    }
                    continue
                }
                guard room else { throw MoveError() }
                let expected = try identity(source)
                let contents = try snapshot(source)
                let pictures = try photos(source)
                // Keep the staging directory in place until the verified marker
                // exists. Its contents, including a torn ready file, are disposable.
                try files.createDirectory(at: staging, withIntermediateDirectories: true)
                try clearStage(for: target)
                try after(name, .staging)
                // Refresh even a previously verified stage after a low-storage launch.
                try coordinator.replacePersistentStore(at: staged, withPersistentStoreFrom: source, type: .sqlite)
                try after(name, .copied)
                guard foldJournal(of: staged), try identity(staged) == expected,
                      try snapshot(staged) == contents, try photos(staged) == pictures else { throw MoveError() }
                try expected.write(to: ready, atomically: true, encoding: .utf8)
                try after(name, .ready)
                try coordinator.replacePersistentStore(at: target, withPersistentStoreFrom: staged, type: .sqlite)
                try after(name, .installed)
                guard try identity(target) == expected, try snapshot(target) == contents,
                      try photos(target) == pictures, foldJournal(of: target) else { throw MoveError() }
                try flushCopy(target)
                try after(name, .synced)
                try files.moveItem(at: ready, to: verified)
                try after(name, .verified)
            }

            // Make the marker durable before removing anything from the original.
            try flush(verified, full: true)
            try flush(directory, full: true)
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
            let photos = support(source)
            if exists(photos) { try files.removeItem(at: photos) }
            try after(name, .retired)
            try files.removeItem(at: verified)
            try after(name, .finished)
        }
    }

    /// Flush external photos before the store and its directory. A full sync
    /// also asks the device to commit its write cache.
    private static func flushCopy(_ target: URL) throws {
        func flushTree(_ directory: URL) throws {
            for item in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey]) {
                if try item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true { try flushTree(item) }
                else { try flush(item) }
            }
            try flush(directory)
        }
        let folder = support(target)
        if FileManager.default.fileExists(atPath: folder.path) { try flushTree(folder) }
        try flush(target, full: true)
        try flush(target.deletingLastPathComponent(), full: true)
    }

    private static func flush(_ url: URL, full: Bool = false) throws {
        let fd = Darwin.open(url.path, O_RDONLY)
        guard fd >= 0 else { throw MoveError() }
        defer { Darwin.close(fd) }
        if full {
            if fcntl(fd, F_FULLFSYNC) == 0 { return }
            guard url.hasDirectoryPath else { throw MoveError() }
        }
        guard fsync(fd) == 0 else { throw MoveError() }
    }

    /// Compare every entity count and the last row number, including the
    /// newest history transaction, without migrating a legacy model to read it.
    static func snapshot(_ store: URL) throws -> [String: String] {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(store.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { throw MoveError() }
        func column(_ sql: String) throws -> [String] {
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw MoveError() }
            var values: [String] = []
            while true {
                switch sqlite3_step(statement) {
                case SQLITE_DONE: return values
                case SQLITE_ROW:
                    guard let value = sqlite3_column_text(statement, 0) else { throw MoveError() }
                    values.append(String(cString: value))
                default: throw MoveError()
                }
            }
        }
        guard try column("PRAGMA quick_check") == ["ok"] else { throw MoveError() }
        var result: [String: String] = [:]
        let tables = "FROM pragma_table_list WHERE schema='main' AND type='table' AND name NOT LIKE 'sqlite_%'"
        let keyed = try Set(column("SELECT name \(tables) AND wr=1"))
        for name in try column("SELECT name \(tables)") {
            let table = name.replacingOccurrences(of: "\"", with: "\"\"")
            let newest = keyed.contains(name) ? "0" : "coalesce(max(rowid), 0)"
            result[name] = try column("SELECT count(*) || ':' || \(newest) FROM \"\(table)\"").first
        }
        return result
    }

    /// Whether everything in the journal is now in the file itself.
    static func foldJournal(of store: URL) -> Bool {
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
