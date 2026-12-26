import CoreData
import XCTest
@testable import Mina

/// The iPad was offline. What was corrected on it arrives between the backup of
/// a child's log and its removal, for which Mina waits until iCloud is quiet.
@MainActor
final class EditedWhileRemovingTests: XCTestCase {
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private var logbook: Logbook!
    private var backups: AutoBackup!
    private var bea: Baby!
    private var bottle: LogEntry!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() async throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        clear()
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        backups = AutoBackup(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        backups.freeSpace = { _ in 10_000_000_000 }
        _ = try logbook.createBaby(name: "Ada", birthDate: start, in: context)
        bea = try logbook.createBaby(name: "Bea", birthDate: start, in: context)
        var draft = EntryDraft(kind: .bottle, startedAt: start.addingTimeInterval(0.25))
        draft.amountML = 90
        bottle = try logbook.add(draft, to: bea, in: context)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: backups.root)
        clear()
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks
        (logbook, backups, bea, bottle) = (nil, nil, nil, nil)
    }

    private func clear() {
        for key in [Prefs.selectedBabyKey, RemovedLogs.key] { Prefs.defaults.removeObject(forKey: key) }
    }

    /// Runs `change` once, after the first backup: Mina asks before it, after it,
    /// and right before the log goes. Returns how many backups that took, and the last.
    private func remove(_ change: @escaping () throws -> Void = {}) async throws -> (backups: Int, last: Backup.File) {
        let id = try XCTUnwrap(bea.id)
        var asked = 0
        try await RemoveBaby.remove(bea, in: context, logbook: logbook, backups: backups, patience: 0) {
            asked += 1
            if asked == 2 { do { try change() } catch { XCTFail("\(error)") } }
            return .yes
        }
        XCTAssertEqual(try context.fetch(Baby.request()).map(\.displayName), ["Ada"])
        let copies = backups.copies(of: id)
        return (copies.count, try Backup.decode(Data(contentsOf: XCTUnwrap(copies.first).url)))
    }

    func testAnAmountCorrectedMeanwhileIsInTheBackup() async throws {
        let removed = try await remove {
            self.bottle.amountML = 120
            try self.context.save()
        }
        XCTAssertEqual(removed.last.entries.map(\.amountML), [120])
    }

    func testAPictureAddedMeanwhileIsInTheBackup() async throws {
        let removed = try await remove {
            (self.bottle.photo, self.bottle.photoThumb) = (Data(repeating: 7, count: 500), Data([1, 2, 3]))
            try self.context.save()
        }
        XCTAssertNotNil(removed.last.entries.first?.photo)
        let folders = try FileManager.default.subpathsOfDirectory(atPath: backups.root.path)
        XCTAssertEqual(folders.filter { $0.hasSuffix(".jpg") }.count, 1)
    }

    func testAPictureReplacedMeanwhileGetsAnotherBackup() async throws {
        let id = try XCTUnwrap(bea.id)
        (bottle.photo, bottle.photoThumb) = (Data([1, 2]), Data([1]))
        try context.save()
        let replacement = Data([3, 4])
        let removed = try await remove {
            (self.bottle.photo, self.bottle.photoThumb) = (replacement, Data([3]))
            try self.context.save()
        }
        XCTAssertEqual(removed.backups, 2)
        let last = try XCTUnwrap(backups.copies(of: id).first)
        let again = try logbook.createBaby(name: "Bea", birthDate: start, in: context)
        XCTAssertEqual(try backups.restore(last, to: again, in: context).lostPictures, 0)
        XCTAssertEqual(logbook.lastFeed(for: again, in: context)?.photo, replacement)
    }

    func testAnEntryLoggedMeanwhileIsInTheBackup() async throws {
        let removed = try await remove { try self.logbook.add(EntryDraft(kind: .diaper, startedAt: self.start), to: self.bea, in: self.context) }
        XCTAssertEqual(removed.last.entries.count, 2)
    }

    /// The file has whole seconds, the log doesn't.
    func testNothingChangedMeanwhileOneBackupWillDo() async throws {
        let removed = try await remove()
        XCTAssertEqual(removed.backups, 1)
        XCTAssertEqual(removed.last.entries.map(\.amountML), [90])
    }
}
