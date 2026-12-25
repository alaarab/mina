import CoreData
import XCTest
@testable import Mina

/// The phone's clock was months ahead for a while, so every copy from then looks newer
/// than today's, and today's was the one to go.
final class BackupAfterWrongClockTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private var root: URL!

    override func setUp() { root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    func testTodaysCopyStaysBesideOnesFromAClockThatWasAhead() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        let backups = AutoBackup(root: root), id = try XCTUnwrap(baby.id)
        var last: LogEntry?
        func save(on day: Double) throws -> AutoBackup.Copy {
            last = try logbook.add(EntryDraft(kind: .bath, startedAt: start.addingTimeInterval(day * 60)), to: baby, in: context)
            return try XCTUnwrap(backups.save(baby, in: context, now: start.addingTimeInterval(day * 86_400)))
        }
        for day in [90.0, 97, 104, 111, 118, 119, 120, 121, 122, 123, 124] { _ = try save(on: day) }
        XCTAssertEqual(backups.copies(of: id).count, AutoBackup.daily + AutoBackup.weekly, "as many as there can be")

        // The clock is right again. Two were logged by mistake, so today's isn't the fullest either.
        for _ in 0..<2 {
            try logbook.delete(try XCTUnwrap(last), in: context)
            last = try XCTUnwrap(context.fetch(LogEntry.request()).first)
        }
        let today = try save(on: 10)
        XCTAssertTrue(FileManager.default.fileExists(atPath: today.url.path))
        XCTAssertTrue(backups.copies(of: id).contains(today))
    }
}
