import CoreData
import XCTest
@testable import Mina

/// The first screen when a log is gone and its automatic backups are still on
/// the phone.
@MainActor
final class LostLogTests: XCTestCase {
    /// A phone that can run full, as in `FailedSaveTests`.
    private final class FullContext: NSManagedObjectContext, @unchecked Sendable {
        /// How many saves still go through. Nil for all.
        var room: Int?
        override func save() throws {
            if let room {
                guard room > 0 else { throw CocoaError(.fileWriteOutOfSpace) }
                self.room = room - 1
            }
            try super.save()
        }
    }

    private struct Phone {
        let persistence = PersistenceController(inMemory: true)
        let context = FullContext(concurrencyType: .mainQueueConcurrencyType)
        var backups = AutoBackup(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var logbook: Logbook { Logbook(persistence: persistence) }
        var babies: [Baby] { get throws { try context.fetch(Baby.request()) } }

        init() { context.persistentStoreCoordinator = persistence.container.persistentStoreCoordinator }

        /// A log with this many bottles, twenty minutes apart, backed up and then gone.
        @discardableResult
        func lose(_ name: String, bottles: Int = 3, pictures: Int = 0, on day: Double = 0) throws -> UUID {
            let baby = try logbook.createBaby(name: name, birthDate: start, in: context)
            baby.birthDate = start   // as an older version saved it
            for index in 0..<(bottles + pictures) {
                var draft = EntryDraft(kind: index < bottles ? .bottle : .milestone, startedAt: start.addingTimeInterval(Double(index) * 1200))
                draft.amountML = index < bottles ? 90 : 0
                if index >= bottles { draft.photo = EntryPhoto(full: Data(repeating: UInt8(index), count: 3000), thumb: Data([UInt8(index), 1])) }
                try logbook.add(draft, to: baby, in: context)
            }
            try backups.save(baby, in: context, now: start.addingTimeInterval(day * 86_400), isLast: true)
            let id = try XCTUnwrap(baby.id)
            context.delete(baby)
            try context.save()
            return id
        }

        func putBack(_ logs: [LostLog]? = nil) throws -> String? { try backups.putBack(logs ?? backups.lostLogs(), logbook: logbook, in: context) }

        func entries(of baby: Baby) -> [LogEntry] { logbook.entries(for: baby, from: .distantPast, in: context) }
    }

    private nonisolated static let start = Date(timeIntervalSince1970: 1_780_000_000)
    private let start = LostLogTests.start
    private var phone = Phone()

    override func setUp() async throws {
        phone = Phone()
        phone.backups.freeSpace = { _ in 10_000_000_000 }
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: phone.backups.root)
        Prefs.selectedBabyID = nil
        Prefs.defaults.removeObject(forKey: "merge.into")
    }

    // MARK: What is offered

    func testAFirstInstallAndDeletedBackupsOfferNothing() async throws {
        XCTAssertEqual(phone.backups.lostLogs(), [])
        try phone.lose("Olivia")
        XCTAssertEqual(phone.backups.lostLogs().count, 1)
        try phone.backups.deleteAll()
        XCTAssertEqual(phone.backups.lostLogs(), [])
    }

    func testTheNewestOneIsOfferedWithWhoseItIs() async throws {
        let id = try phone.lose("Olivia", bottles: 5, on: 2)
        // An older one of the same log, with less in it.
        var older = try Backup.decode(Data(contentsOf: XCTUnwrap(phone.backups.copies(of: id).first).url))
        older.entries.removeLast(2)
        let folder = phone.backups.root.appendingPathComponent(id.uuidString)
        try Backup.encode(older, as: .sortedKeys).write(to: folder.appendingPathComponent("\(Int(start.timeIntervalSince1970))-3.json"))
        let lost = phone.backups.lostLogs()
        XCTAssertEqual(lost.map(\.id), [id])
        XCTAssertEqual(lost.first?.name, "Olivia")
        XCTAssertEqual(lost.first?.birthDate, start)
        XCTAssertEqual(lost.first?.copy.entries, 5)
        XCTAssertEqual(LostLogWords.title(lost), "Olivia's log is backed up on this phone")
        XCTAssertTrue(LostLogWords.detail(lost[0]).hasPrefix("5 entries, as of "), LostLogWords.detail(lost[0]))

        // Half written: the one before it can still be put back.
        try Data("{".utf8).write(to: XCTUnwrap(lost.first).copy.url)
        XCTAssertEqual(phone.backups.lostLogs().map(\.copy.entries), [3])
    }

    /// A log merged away months ago, then another for the same child.
    func testOfTwoWithOneNameOnlyTheNewerIsTicked() async throws {
        let old = try phone.lose("olivia", on: 0), new = try phone.lose("Olivia", on: 30), twin = try phone.lose("Emma", on: 30)
        let lost = phone.backups.lostLogs()
        XCTAssertEqual(Set(lost.map(\.id)), [old, new, twin])
        XCTAssertEqual(LostLog.olderOfTheSameName(lost), [old])
    }

    // MARK: Putting it back

    func testOneTapBringsAllOfItBack() async throws {
        let old = try phone.lose("Olivia", bottles: 2, pictures: 1)
        XCTAssertNil(try phone.putBack())
        let baby = try XCTUnwrap(phone.babies.first)
        XCTAssertEqual(try phone.babies.count, 1)
        XCTAssertEqual(baby.name, "Olivia")
        XCTAssertEqual(baby.birthDate, start)
        XCTAssertEqual(Prefs.selectedBabyID, baby.id)
        let entries = phone.entries(of: baby)
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(entries.first?.photo, Data(repeating: 2, count: 3000))
        XCTAssertFalse(phone.context.hasChanges)

        // Her backups go on where they were, under the log's new id.
        let id = try XCTUnwrap(baby.id)
        XCTAssertNotEqual(id, old)
        XCTAssertEqual(phone.backups.lostLogs(notOf: [id]), [])
        let copy = try XCTUnwrap(phone.backups.copies(of: id).first)
        XCTAssertEqual(try phone.backups.missing(from: copy, in: baby, context: phone.context).entries.count, 0)
    }

    func testTwinsComeBackTogetherEachWithTheirOwn() async throws {
        try phone.lose("Olivia", bottles: 2)
        try phone.lose("Emma", bottles: 4)
        XCTAssertNil(try phone.putBack())
        XCTAssertEqual(try phone.babies.map(\.name), ["Emma", "Olivia"])
        XCTAssertEqual(try phone.babies.map { phone.entries(of: $0).count }, [4, 2])
    }

    /// A shortcut for one twin, made before her log was merged away, or after.
    func testTheOldIdsFindTheLogThatIsBack() async throws {
        try phone.lose("Emma")
        let own = try phone.lose("Olivia"), shared = UUID()
        Prefs.defaults.set([own.uuidString: shared.uuidString], forKey: "merge.into")
        XCTAssertNil(phone.logbook.baby(own, among: try phone.babies))
        XCTAssertNil(try phone.putBack())
        for id in [own, shared] { XCTAssertEqual(phone.logbook.baby(id, among: try phone.babies)?.name, "Olivia") }
        XCTAssertNil(phone.logbook.baby(UUID(), among: try phone.babies))
    }

    /// iCloud or an invite was faster than the tap.
    func testNothingIsAddedOnceALogIsHere() async throws {
        try phone.lose("Olivia")
        let lost = phone.backups.lostLogs()
        let arrived = try phone.logbook.createBaby(name: "Olivia", birthDate: start, in: phone.context)
        XCTAssertEqual(try phone.putBack(lost), LostLogWords.anotherCameFirst)
        XCTAssertEqual(try phone.babies, [arrived])
        XCTAssertEqual(phone.entries(of: arrived), [])
        XCTAssertEqual(phone.backups.lostLogs(), lost)
    }

    // MARK: When it can't

    func testAFullPhoneLeavesNoEmptyLogAndCanTryAgain() async throws {
        try phone.lose("Olivia")
        phone.context.room = 0
        XCTAssertThrowsError(try phone.putBack()) { error in
            XCTAssertTrue(LostLogWords.failure(error).hasPrefix("This phone is out of storage."), LostLogWords.failure(error))
            XCTAssertTrue(LostLogWords.failure(error).contains("still here"))
        }
        XCTAssertEqual(try phone.babies, [])
        XCTAssertFalse(phone.context.hasChanges, "a failed one must not go out with the next save")
        phone.context.room = nil
        XCTAssertNil(try phone.putBack())
        XCTAssertEqual(try phone.babies.map { phone.entries(of: $0).count }, [3])
    }

    func testABackupThatCanNoLongerBeReadLeavesNoEmptyLog() async throws {
        try phone.lose("Olivia")
        let lost = phone.backups.lostLogs()
        try Data("{".utf8).write(to: lost[0].copy.url)
        XCTAssertThrowsError(try phone.putBack(lost))
        XCTAssertEqual(try phone.babies, [])
        XCTAssertFalse(phone.context.hasChanges)
    }

    /// With pictures it goes in parts. What is back stays, and it says where the rest is.
    func testStoppedHalfwayItSaysSoAndTheRestCanFollow() async throws {
        try phone.lose("Olivia", bottles: 2, pictures: 3)
        phone.backups.batch = 4000
        phone.context.room = 1
        let notice = try XCTUnwrap(phone.putBack())
        XCTAssertTrue(notice.hasPrefix("2 entries of Olivia's log are back, then it stopped. This phone is out of storage."), notice)
        phone.context.room = nil
        let baby = try XCTUnwrap(phone.babies.first)
        XCTAssertEqual(phone.entries(of: baby).count, 2)
        let newest = try XCTUnwrap(phone.backups.copies(of: XCTUnwrap(baby.id)).first, "under her name in Automatic backups")
        XCTAssertEqual(try phone.backups.restore(newest, to: baby, in: phone.context).entries, 3)
    }

    func testTheSecondTwinThatFailsIsNamed() async throws {
        try phone.lose("Emma", on: 1)
        try phone.lose("Olivia", on: 2)
        phone.context.room = 1
        let notice = try XCTUnwrap(phone.putBack())
        XCTAssertTrue(notice.hasPrefix("Emma's log isn't back. This phone is out of storage."), notice)
        XCTAssertEqual(try phone.babies.map(\.name), ["Olivia"])
        XCTAssertEqual(phone.backups.lostLogs(notOf: Set(try phone.babies.compactMap(\.id))).map(\.name), ["Emma"])
    }

    func testAPictureThatIsMissingIsSaid() async throws {
        let id = try phone.lose("Olivia", pictures: 1)
        let folder = phone.backups.root.appendingPathComponent(id.uuidString)
        for file in try FileManager.default.contentsOfDirectory(atPath: folder.path) where file.hasSuffix("jpg") {
            try FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
        XCTAssertEqual(try phone.putBack(), "Olivia's log is back, but 1 photo could not be put back.")
        XCTAssertEqual(try phone.babies.map { phone.entries(of: $0).count }, [4])
    }

    // MARK: Whether it may still come by itself

    func testICloudIsHeardFirst() async {
        func step(_ signedOut: Bool = false, _ answered: Bool = false, _ waited: Bool = false) -> LostLog.Step {
            .init(isSignedOut: signedOut, hasAnswered: answered, hasWaited: waited)
        }
        XCTAssertEqual(step(), .checking)
        XCTAssertEqual(step(false, true), .ready)
        XCTAssertEqual(step(false, false, true), .unanswered)
        XCTAssertEqual(step(true, true, true), .signIn, "what it said before doesn't count")
    }

    func testAnImportThatFailedOrIsRunningIsNoAnswer() async {
        func isDone(_ own: String?, _ shared: String?) -> Bool {
            var steps = ["Your log Setup": "ok 3:10 AM"]
            steps["Your log Import"] = own
            steps["Shared log Import"] = shared
            return LostLog.isDone(LostLog.imports(steps))
        }
        XCTAssertFalse(isDone(nil, nil))
        XCTAssertFalse(isDone("running…", nil))
        XCTAssertFalse(isDone("failed 3:10 AM", "ok 3:10 AM"))
        XCTAssertFalse(isDone(nil, "ok 3:10 AM"))
        XCTAssertFalse(isDone("ok 3:10 AM", "running…"))
        XCTAssertTrue(isDone("ok 3:10 AM", nil))
        XCTAssertTrue(isDone("ok 3:10 AM", "failed 3:10 AM"), "her own log is what the backup is of")
    }
}
