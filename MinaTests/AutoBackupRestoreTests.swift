import CoreData
import XCTest
@testable import Mina

/// Going back to a copy with more pictures than fit in memory: in parts, each
/// whole, so that stopping in between costs nothing but another tap.
final class AutoBackupRestoreTests: XCTestCase {
    private struct Broken: Error {}
    private final class CountingContext: NSManagedObjectContext, @unchecked Sendable {
        var saves = 0
        var failingSave: Int?
        var picturesPerSave: [Int] = []
        override func save() throws {
            saves += 1
            if saves == failingSave { throw Broken() }
            let request = LogEntry.request()
            picturesPerSave.append(((try? fetch(request)) ?? []).filter { $0.photo != nil }.count)
            try super.save()
        }
    }

    private var persistence: PersistenceController!
    private var logbook: Logbook!
    private var context: CountingContext!
    private var baby: Baby!
    private var backups: AutoBackup!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = CountingContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = persistence.container.persistentStoreCoordinator
        baby = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        backups = AutoBackup(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        backups.freeSpace = { _ in .max }
        backups.batch = 5_000
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: backups.root)
        Prefs.defaults.removeObject(forKey: AutoBackup.failingKey)
    }

    private func picture(_ index: Int) -> Data { Data(repeating: UInt8(index), count: 2_000) }

    /// Seven entries with a picture and one without, in a copy and no longer in the log.
    private func lostLog() throws -> AutoBackup.Copy {
        for index in 1...8 {
            var draft = EntryDraft(kind: .note, startedAt: start.addingTimeInterval(Double(index) * 60))
            draft.note = "\(index)"
            if index < 8 { draft.photo = EntryPhoto(full: picture(index), thumb: Data([UInt8(index), 1])) }
            try logbook.add(draft, to: baby, in: context)
        }
        return try copyAndClear()
    }

    private func copyAndClear() throws -> AutoBackup.Copy {
        let copy = try XCTUnwrap(backups.save(baby, in: context, now: start.addingTimeInterval(86_400)))
        for entry in log { context.delete(entry) }
        try context.save()
        context.saves = 0
        context.picturesPerSave = []
        return copy
    }

    private var log: [LogEntry] { logbook.entries(for: baby, from: .distantPast, in: context) }

    private func assertWhole(_ entries: [LogEntry], file: StaticString = #filePath, line: UInt = #line) {
        for entry in entries {
            let index = Int(entry.note ?? "") ?? 0
            XCTAssertEqual(entry.photo, index < 8 ? picture(index) : nil, "entry \(index)", file: file, line: line)
        }
    }

    private func pictureFile(of entry: UUID, beside copy: AutoBackup.Copy) throws -> URL {
        let folder = copy.url.deletingLastPathComponent()
        let name = try XCTUnwrap(FileManager.default.contentsOfDirectory(atPath: folder.path).first { $0.hasPrefix(entry.uuidString) })
        return folder.appendingPathComponent(name)
    }

    /// Stands for a file that can't be read now.
    private func lock(_ url: URL) throws {
        try FileManager.default.moveItem(at: url, to: url.appendingPathExtension("locked"))
        try FileManager.default.createSymbolicLink(at: url, withDestinationURL: url.appendingPathExtension("nowhere"))
    }

    private func unlock(_ url: URL) throws {
        try FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: url.appendingPathExtension("locked"), to: url)
    }

    func testPicturesGoBackAFewAtATime() throws {
        let copy = try lostLog()
        let result = try backups.restore(copy, to: baby, in: context)
        XCTAssertEqual(result.entries, 8)
        XCTAssertEqual(result.lostPictures, 0)
        XCTAssertEqual(context.picturesPerSave, [3, 6, 7], "three of 2 KB pass the 5 KB that are read at once")
        XCTAssertEqual(log.count, 8)
        assertWhole(log)
    }

    func testStoppedByAFailedSaveTheRestComesWithAnotherTap() throws {
        let copy = try lostLog()
        context.failingSave = 2
        XCTAssertThrowsError(try backups.restore(copy, to: baby, in: context)) { error in
            XCTAssertEqual((error as? Backup.Stopped)?.added, 4)
            XCTAssertTrue(AutoBackupWords.failure(error).hasPrefix("Put back 4 entries, then it stopped."), AutoBackupWords.failure(error))
        }
        XCTAssertFalse(context.hasChanges, "nothing half put back is left to be saved with the next feed")
        XCTAssertEqual(log.map(\.note), ["8", "7", "6", "5"], "the newest are back, whole")
        assertWhole(log)

        XCTAssertEqual(try backups.restore(copy, to: baby, in: context).entries, 4)
        XCTAssertEqual(log.count, 8)
        assertWhole(log)
        XCTAssertEqual(try backups.restore(copy, to: baby, in: context).entries, 0)
    }

    func testStoppedBeforeAnythingIsBackItSaysTheLogHasNotChanged() throws {
        let copy = try lostLog()
        context.failingSave = 1
        XCTAssertThrowsError(try backups.restore(copy, to: baby, in: context)) { XCTAssertNil($0 as? Backup.Stopped) }
        XCTAssertEqual(log.count, 0)
    }

    /// The phone locks itself halfway: its entry would come back without the
    /// picture, and never be missing again.
    func testAPhoneThatLocksHalfwayLosesNoPicture() throws {
        let copy = try lostLog()
        let second = try XCTUnwrap(Backup.decode(Data(contentsOf: copy.url)).entries.first { $0.note == "2" })
        let file = try pictureFile(of: second.id, beside: copy)
        // The copy itself is read first, while the phone is still open.
        try lock(file)
        let missing = try backups.missing(from: copy, in: baby, context: context)
        XCTAssertEqual(missing.entries.count, 8)
        final class Once { var done = false }
        let once = Once()
        let observer = NotificationCenter.default.addObserver(forName: .NSManagedObjectContextDidSave, object: context, queue: nil) { [self] _ in
            if !once.done { once.done = true; try? lock(copy.url) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        XCTAssertThrowsError(try backups.restore(copy, to: baby, in: context)) { XCTAssertNotNil($0 as? Backup.Stopped) }
        XCTAssertFalse(log.contains { $0.note == "2" })
        assertWhole(log)

        try unlock(copy.url)
        try unlock(file)
        let result = try backups.restore(copy, to: baby, in: context)
        XCTAssertEqual(result.lostPictures, 0)
        XCTAssertEqual(log.count, 8)
        assertWhole(log)
    }

    /// Only the picture is gone, not the phone locked: no reason to keep the rest back.
    func testADamagedPictureDoesNotStopTheRest() throws {
        let copy = try lostLog()
        let second = try XCTUnwrap(Backup.decode(Data(contentsOf: copy.url)).entries.first { $0.note == "2" })
        try lock(pictureFile(of: second.id, beside: copy))
        let result = try backups.restore(copy, to: baby, in: context)
        XCTAssertEqual(result.entries, 8)
        XCTAssertEqual(result.lostPictures, 1)
    }

    /// A nap nobody ended is over when the next one starts, also if that one
    /// went back in an earlier part.
    func testATimerEndsAtTheNextOneInAnotherPart() throws {
        try logbook.add(EntryDraft(kind: .sleep, startedAt: start), to: baby, in: context)
        for index in 1...6 {
            var nap = EntryDraft(kind: .sleep, startedAt: start.addingTimeInterval(Double(index) * 7200))
            nap.endedAt = nap.startedAt.addingTimeInterval(1800)
            nap.photo = EntryPhoto(full: picture(index), thumb: Data([UInt8(index), 1]))
            try logbook.add(nap, to: baby, in: context)
        }
        let copy = try copyAndClear()
        XCTAssertEqual(try backups.restore(copy, to: baby, in: context).entries, 7)
        XCTAssertGreaterThan(context.saves, 1)
        XCTAssertEqual(log.last?.startedAt, start)
        XCTAssertEqual(log.last?.endedAt, start.addingTimeInterval(7200))
    }

    // MARK: Copies that don't get made

    func testCopiesThatKeepFailingAreMentionedAfterADay() throws {
        let id = try XCTUnwrap(baby.id)
        func day(_ days: Double) -> Date { start.addingTimeInterval(days * 86_400) }
        XCTAssertNil(backups.failingSince(id, now: day(9)), "not made yet is not a failure")
        try logbook.add(EntryDraft(kind: .bottle, startedAt: start), to: baby, in: context)
        // A file where the folder belongs.
        try Data("x".utf8).write(to: backups.root)
        backups.trySaving(baby, in: context, now: day(0))
        XCTAssertNil(backups.failingSince(id, now: day(0.5)), "once is no news")
        for days in [1.0, 2, 3] { backups.trySaving(baby, in: context, now: day(days)) }
        XCTAssertEqual(backups.failingSince(id, now: day(3.1)), day(0), "since the first")

        try FileManager.default.removeItem(at: backups.root)
        backups.trySaving(baby, in: context, now: day(4))
        XCTAssertEqual(backups.copies(of: id).count, 1)
        XCTAssertNil(backups.failingSince(id, now: day(9)))
    }
}
