import CoreData
import XCTest
@testable import Mina

/// Today's backup is made 15 seconds after Mina is opened, and takes the oldest
/// daily one away. A parent who opened Mina to put that one back is on the
/// backups screen by then.
final class BackupOnScreenTests: XCTestCase {
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!; return c }()
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var ada: Baby!
    private var backups: AutoBackup!

    override func setUpWithError() throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        ada = try logbook.createBaby(name: "Ada", birthDate: start, in: context)
        backups = AutoBackup(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        backups.freeSpace = { _ in 10_000_000_000 }
    }

    override func tearDown() {
        AutoBackup.isOnScreen = false
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks
        try? FileManager.default.removeItem(at: backups.root)
    }

    private func day(_ days: Double) -> Date { start.addingTimeInterval(days * 86_400) }
    private func save(on days: Double) throws { try backups.save(ada, in: context, now: day(days), calendar: calendar) }

    func testTheOneBeingPutBackStaysUntilThePageIsClosed() throws {
        var smile: LogEntry?
        for number in 0..<12 {
            try logbook.add(EntryDraft(kind: .bottle, startedAt: day(Double(number))), to: ada, in: context)
            if number == 5 {
                var draft = EntryDraft(kind: .milestone, startedAt: day(5))
                draft.photo = EntryPhoto(full: Data(repeating: 7, count: 500), thumb: Data([1, 2, 3]))
                smile = try logbook.add(draft, to: ada, in: context)
            }
            if number == 6, let smile { try logbook.delete(smile, in: context) }
            try save(on: Double(number))
        }
        let id = try XCTUnwrap(ada.id)
        let copy = try XCTUnwrap(backups.copies(of: id).first { $0.date == day(5) }, "the only one with her first smile")

        AutoBackup.isOnScreen = true
        XCTAssertEqual(try backups.missing(from: copy, in: ada, context: context).entries.count, 1)
        try logbook.add(EntryDraft(kind: .bottle, startedAt: day(12)), to: ada, in: context)
        try save(on: 12)
        XCTAssertEqual(backups.copies(of: id).first?.date, day(12), "today's is made all the same")
        let result = try backups.restore(copy, to: ada, in: context)
        XCTAssertEqual([result.entries, result.lostPictures], [1, 0])
        let back = logbook.entries(for: ada, from: .distantPast, in: context).first { $0.kind == .milestone }
        XCTAssertEqual(back?.photo?.count, 500)

        AutoBackup.isOnScreen = false
        try save(on: 13)
        XCTAssertFalse(backups.copies(of: id).contains(copy), "it goes with the next one")
    }
}
