import CoreData
import XCTest
@testable import Mina

/// The phone's date was set ahead, by hand or for a game, and is right again.
/// A backup made meanwhile looks newer than any after it.
final class LastBackupDateTests: XCTestCase {
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private let now = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded())
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var ada: Baby!

    override func setUpWithError() throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        ada = try logbook.createBaby(name: "Ada", birthDate: now - 86_400 * 30, in: context)
    }

    override func tearDown() {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks
    }

    /// The first screen puts back the newest one, and a day would be missing from it.
    func testTheBackupBeforeARemovalIsTheNewestWhateverTheClockSaid() throws {
        var backups = AutoBackup(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        backups.freeSpace = { _ in 10_000_000_000 }
        defer { try? FileManager.default.removeItem(at: backups.root) }
        try logbook.add(EntryDraft(kind: .bottle, startedAt: now - 7200), to: ada, in: context)
        try backups.save(ada, in: context, now: now + 86_400)
        try logbook.add(EntryDraft(kind: .bottle, startedAt: now - 3600), to: ada, in: context)
        XCTAssertEqual(try backups.saveLast(ada, in: context, now: now).count, 2)
        let lost = try XCTUnwrap(backups.lostLogs().first)
        XCTAssertEqual(lost.copy.entries, 2)
        XCTAssertEqual(try Backup.decode(Data(contentsOf: lost.copy.url)).exportedAt, now, "a nap going on ends when the backup was made")
    }
}
