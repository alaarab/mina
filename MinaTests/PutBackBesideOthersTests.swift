import CoreData
import XCTest
@testable import Mina

/// The backups screen, with the backup of a log that is gone and another child on
/// screen. It could only go into that child's log, where the two can't be told
/// apart again.
@MainActor
final class PutBackBesideOthersTests: XCTestCase {
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private var logbook: Logbook!
    private var backups: AutoBackup!
    private var mina: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() async throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        backups = AutoBackup(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        backups.freeSpace = { _ in 10_000_000_000 }
        mina = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        try log(2, for: mina)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: backups.root)
        for key in [Prefs.selectedBabyKey, "merge.into"] { Prefs.defaults.removeObject(forKey: key) }
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks
        (logbook, backups, mina) = (nil, nil, nil)
    }

    private func log(_ count: Int, for baby: Baby) throws {
        for index in 0..<count { try logbook.add(EntryDraft(kind: .bottle, startedAt: start.addingTimeInterval(Double(index) * 1200)), to: baby, in: context) }
    }

    /// A log with three bottles that was backed up and is gone.
    private func lose(_ name: String) throws -> LostLog {
        let baby = try logbook.createBaby(name: name, birthDate: start, in: context)
        try log(3, for: baby)
        try backups.save(baby, in: context, isLast: true)
        context.delete(baby)
        try context.save()
        return try XCTUnwrap(backups.lostLogs(notOf: [XCTUnwrap(mina.id)]).first)
    }

    private func counts() throws -> [String: Int] {
        Dictionary(try context.fetch(Baby.request()).map { ($0.displayName, try logbook.entryIDs(for: $0, in: context).count) }) { $0 + $1 }
    }

    func testItIsALogOfItsOwnAgainAndTheOtherIsLeftAlone() async throws {
        let olivia = try lose("Olivia")
        XCTAssertNil(try backups.home(of: olivia.copy, in: context))
        XCTAssertNil(try backups.putBack([olivia], besideOthers: true, logbook: logbook, in: context))
        XCTAssertEqual(try counts(), ["Mina": 2, "Olivia": 3])
        XCTAssertNotEqual(Prefs.selectedBabyID, mina.id, "she is on screen now")
        XCTAssertEqual(backups.lostLogs(notOf: Set(try context.fetch(Baby.request()).compactMap(\.id))), [])
    }

    /// Merged into the log that is here, or put back on the iPad already.
    func testItIsNotPutBackWhereItsEntriesAreAlready() async throws {
        let olivia = try lose("Olivia")
        _ = try backups.restore(olivia.copy, to: mina, in: context)
        XCTAssertEqual(try counts(), ["Mina": 5])
        XCTAssertEqual(try backups.home(of: olivia.copy, in: context), mina)
        XCTAssertThrowsError(try backups.putBack([olivia], besideOthers: true, logbook: logbook, in: context)) {
            XCTAssertTrue($0.localizedDescription.contains("are in Mina's log"), $0.localizedDescription)
        }
        XCTAssertEqual(try counts(), ["Mina": 5])
        XCTAssertEqual(try backups.missing(from: olivia.copy, in: mina, context: context).entries.count, 0)
    }

    /// The first screen's own way is as it was.
    func testTheFirstScreenStillStopsForALogThatCameFirst() async throws {
        let olivia = try lose("Olivia")
        XCTAssertEqual(try backups.putBack([olivia], logbook: logbook, in: context), LostLogWords.anotherCameFirst)
        XCTAssertEqual(try counts(), ["Mina": 2])
    }

    func testTheQuestionWarnsOfMixingTwoChildren() async throws {
        let olivia = try lose("Olivia")
        XCTAssertTrue(LostLogWords.question(olivia, besides: "Mina", canAdd: true).contains("Add them to Mina's log only if both are the same child"))
        XCTAssertFalse(LostLogWords.question(olivia, besides: "Mina", canAdd: false).contains("Add them"))
        XCTAssertTrue(LostLogWords.question(olivia, besides: "Mina", canAdd: false).contains("on one device only"))
        XCTAssertTrue(LostLogWords.back(olivia).hasPrefix("Olivia is back with 3 entries"))
    }
}
