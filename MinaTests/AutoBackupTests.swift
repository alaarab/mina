import CoreData
import XCTest
@testable import Mina

final class AutoBackupTests: XCTestCase {
    private var persistence: PersistenceController!
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private var root: URL!
    private var backups: AutoBackup!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!; return c }()

    override func setUpWithError() throws {
        persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = persistence.container.viewContext
        baby = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        backups = AutoBackup(root: root)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: root) }

    private func day(_ days: Double) -> Date { start.addingTimeInterval(days * 86_400) }

    @discardableResult
    private func log(_ kind: EntryKind = .bottle, on days: Double, note: String = "", photo: EntryPhoto? = nil) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: day(days))
        draft.amountML = kind == .bottle ? 90 : 0
        draft.note = note
        draft.photo = photo
        return try logbook.add(draft, to: baby, in: context)
    }

    @discardableResult
    private func save(on days: Double) throws -> AutoBackup.Copy? { try backups.save(baby, in: context, now: day(days), calendar: calendar) }

    private var copies: [AutoBackup.Copy] { backups.copies(of: baby.id!) }
    private var pictures: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(baby.id!.uuidString).path).filter { $0.hasSuffix(".jpg") }) ?? []
    }

    // MARK: When

    func testOneADayAndOnlyWhenSomethingChanged() throws {
        XCTAssertNil(try save(on: 0), "an empty log is not worth a copy")
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        try log(on: 0)
        XCTAssertEqual(try save(on: 0)?.entries, 1)
        try log(on: 0.1)
        XCTAssertNil(try save(on: 0.1), "there is one from today")
        XCTAssertEqual(try save(on: 1)?.entries, 2)
        XCTAssertNil(try save(on: 2), "nothing changed")
        XCTAssertNil(try save(on: 3))
        XCTAssertEqual(copies.map(\.entries), [2, 1])
        XCTAssertEqual(copies.first?.date, day(1))
        XCTAssertGreaterThan(try XCTUnwrap(copies.first).bytes, 100)
    }

    /// "You can stop sharing at any time, and Apple removes their access."
    func testALogSomebodySharedIsNotCopied() throws {
        let theirs = try logbook.createBaby(name: "Olivia", birthDate: start, in: context)
        XCTAssertEqual(AutoBackup.ownLogs([baby, theirs]) { $0 == theirs }, [baby])
    }

    func testACopyIsAnOrdinaryBackup() throws {
        try log(.note, on: 0, note: "first smile")
        let copy = try XCTUnwrap(save(on: 0))
        let other = try logbook.createBaby(name: "Olivia", birthDate: start, in: context)
        baby.name = "Someone"
        XCTAssertEqual(try Backup.importData(try Data(contentsOf: copy.url), into: other, in: context), 1)
    }

    // MARK: How many

    /// A copy every day for four months, as the app would.
    func testAWeekOfDaysAndAMonthOfWeeksAreKept() {
        var kept: [AutoBackup.Copy] = []
        for index in 0..<120 {
            kept.append(AutoBackup.Copy(url: root.appendingPathComponent("\(index)"), date: day(Double(index)), entries: 10 + index, bytes: 1000))
            let surplus = AutoBackup.surplus(kept)
            kept.removeAll { surplus.contains($0) }
            let ages = kept.map { index - Int($0.url.lastPathComponent)! }.sorted()
            XCTAssertLessThanOrEqual(kept.count, 11)
            XCTAssertEqual(Array(ages.prefix(7)), Array(0...min(6, index)))
            if index > 40 {
                XCTAssertGreaterThanOrEqual(ages.last!, 28, "reaches back past a monthly checkup")
                XCTAssertTrue(zip(ages, ages.dropFirst()).allSatisfy { $1 - $0 <= 13 }, "\(ages)")
            }
        }
    }

    func testCopiesDoNotExpireWhileMinaIsNotOpened() {
        let old = (0..<5).map { AutoBackup.Copy(url: root.appendingPathComponent("\($0)"), date: day(Double($0)), entries: $0) }
        XCTAssertEqual(AutoBackup.surplus(old + [AutoBackup.Copy(url: root, date: day(200), entries: 9)]), [])
    }

    /// The log lost nearly everything, or a new phone is still waiting for iCloud.
    func testAGuttedLogNeverPushesOutTheFullCopy() throws {
        var entries: [LogEntry] = []
        for index in 0..<40 { entries.append(try log(on: Double(index) / 40)) }
        let full = try XCTUnwrap(save(on: 1))
        for entry in entries.dropFirst() { try logbook.delete(entry, in: context) }
        for index in 2..<36 { try log(on: Double(index)); try save(on: Double(index) + 0.01) }
        XCTAssertTrue(copies.contains(full), "still the fullest after five weeks")
        XCTAssertEqual(try backups.missing(from: full, in: baby, context: context).entries.count, 39)
        // The log ends up empty: no copy, and none goes.
        let before = copies
        for entry in logbook.entries(for: baby, from: .distantPast, in: context) { try logbook.delete(entry, in: context) }
        XCTAssertNil(try save(on: 50))
        XCTAssertEqual(copies, before)
    }

    func testTheSizeLimitDropsTheOldestButNeverTheLastTwoOrTheFullest() {
        let copies = (0..<11).map { AutoBackup.Copy(url: root.appendingPathComponent("\($0)"), date: day(Double(-$0 * 7)), entries: $0 == 9 ? 99 : 50, bytes: 12_000_000) }
        let kept = copies.filter { !AutoBackup.surplus(copies).contains($0) }
        XCTAssertEqual(kept.map(\.url.lastPathComponent), ["0", "1", "2", "3", "9"])
        let huge = copies.map { AutoBackup.Copy(url: $0.url, date: $0.date, entries: 5, bytes: 80_000_000) }
        XCTAssertEqual(huge.count - AutoBackup.surplus(huge).count, 2)
    }

    // MARK: Going back

    func testDeletedEntriesComeBackAndNothingElseChanges() throws {
        let deleted = try log(.note, on: 0, note: "first smile"), edited = try log(on: 0.1)
        deleted.createdAt = day(0.01)
        try context.save()
        let id = deleted.id
        let copy = try XCTUnwrap(save(on: 1))
        try logbook.delete(deleted, in: context)
        edited.amountML = 120
        try context.save()
        try log(on: 1.5)

        let result = try backups.restore(copy, to: baby, in: context)
        XCTAssertEqual(result.entries, 1)
        XCTAssertEqual(result.lostPictures, 0)
        let entries = logbook.entries(for: baby, from: .distantPast, in: context)
        XCTAssertEqual(entries.count, 3)
        let back = try XCTUnwrap(entries.first { $0.id == id })
        XCTAssertEqual(back.note, "first smile")
        XCTAssertEqual(back.createdAt, day(0.01))
        XCTAssertEqual(edited.amountML, 120, "an edit is not undone")
        XCTAssertEqual(try backups.restore(copy, to: baby, in: context).entries, 0, "twice adds nothing")
    }

    /// The other parent stopped sharing: her log is gone from this phone.
    func testALogThatIsGoneCanGoIntoANewOne() throws {
        try log(on: 0); try log(on: 0.1)
        let copy = try XCTUnwrap(save(on: 1)), id = try XCTUnwrap(baby.id)
        let twin = try logbook.createBaby(name: "Olivia", birthDate: start, in: context)
        XCTAssertEqual(backups.copies(notOf: [id, twin.id!]), [])
        context.delete(baby)
        try context.save()
        XCTAssertEqual(backups.copies(notOf: [twin.id!]), [copy])
        let again = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        XCTAssertThrowsError(try backups.restore(copy, to: twin, in: context), "not into her sister's")
        XCTAssertEqual(try backups.restore(copy, to: again, in: context).entries, 2)
    }

    // MARK: Pictures

    func testAPictureIsKeptOnceForAsLongAsACopyHasItsEntry() throws {
        func photo(_ byte: UInt8) -> EntryPhoto { EntryPhoto(full: Data(repeating: byte, count: 3000), thumb: Data([byte, 1])) }
        let gone = try log(.note, on: 0, note: "rash", photo: photo(1))
        let stays = try log(.milestone, on: 0.1, photo: photo(2))
        let first = try XCTUnwrap(save(on: 0.2))
        XCTAssertLessThan(first.bytes, 2000, "the pictures are not in the copy")
        let stored = pictures
        XCTAssertEqual(stored.count, 2)
        try log(on: 1); try save(on: 1)
        XCTAssertEqual(Set(pictures), Set(stored), "not a second time")
        XCTAssertEqual(stays.photo, photo(2).full, "and the log still has its own")

        try logbook.delete(gone, in: context)
        try log(on: 2); try save(on: 2)
        XCTAssertEqual(pictures.count, 2, "the first copies still have that entry")
        XCTAssertEqual(try backups.missing(from: first, in: baby, context: context).entries.first?.note, "rash")

        // Five weeks on no copy has it. More has been logged, so the first isn't the fullest either.
        for index in 3..<60 { try log(on: Double(index)); try save(on: Double(index)) }
        XCTAssertFalse(copies.contains(first))
        XCTAssertEqual(pictures, stored.filter { $0.hasPrefix(stays.id!.uuidString) })
    }

    func testEachCopyKeepsItsOwnPictureUntilItGoes() throws {
        backups.freeSpace = { _ in .max }
        let first = EntryPhoto(full: Data([1, 2]), thumb: Data([1]))
        let second = EntryPhoto(full: Data([3, 4]), thumb: Data([3]))
        let entry = try log(.note, on: 0, photo: first)
        let old = try XCTUnwrap(save(on: 0))
        let oldName = try XCTUnwrap(pictures.first)
        let version = try XCTUnwrap(Backup.decode(Data(contentsOf: old.url)).entries.first?.photoVersion)
        XCTAssertEqual(oldName, "\(try XCTUnwrap(entry.id).uuidString)-\(version).jpg")
        (entry.photo, entry.photoThumb) = (second.full, second.thumb)
        try context.save()
        let new = try XCTUnwrap(save(on: 1))
        XCTAssertNil(try save(on: 2), "the same picture gives the same file")
        XCTAssertEqual(pictures.count, 2)

        for (copy, picture) in [(old, first), (new, second)] {
            let again = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
            XCTAssertEqual(try backups.restore(copy, to: again, in: context).lostPictures, 0)
            XCTAssertEqual(logbook.entries(for: again, from: .distantPast, in: context).first?.photo, picture.full)
        }

        for week in 1...12 { try log(on: Double(week * 7)); try save(on: Double(week * 7)) }
        XCTAssertFalse(copies.contains(old))
        XCTAssertFalse(pictures.contains(oldName))
        XCTAssertEqual(pictures.count, 1)
    }

    func testNoRoomForAReplacementDoesNotBringBackTheOldPicture() throws {
        backups.freeSpace = { _ in .max }
        let entry = try log(.note, on: 0, photo: EntryPhoto(full: Data([1, 2]), thumb: Data([1])))
        try save(on: 0)
        (entry.photo, entry.photoThumb) = (Data([3, 4]), Data([3]))
        try context.save()
        backups.freeSpace = { _ in AutoBackup.roomForPictures - 1 }
        let copy = try XCTUnwrap(save(on: 1))
        XCTAssertEqual(pictures.count, 1)
        try logbook.delete(entry, in: context)
        let result = try backups.restore(copy, to: baby, in: context)
        XCTAssertEqual(result.entries, 1)
        XCTAssertEqual(result.lostPictures, 1)
        XCTAssertNil(logbook.entries(for: baby, from: .distantPast, in: context).first?.photo)
    }

    func testACopyFromBeforePictureVersionsStillFindsItsPicture() throws {
        backups.freeSpace = { _ in .max }
        let photo = EntryPhoto(full: Data([1, 2]), thumb: Data([1]))
        let entry = try log(.note, on: 0, photo: photo)
        let copy = try XCTUnwrap(save(on: 0))
        var file = try Backup.decode(Data(contentsOf: copy.url))
        file.entries[0].photoVersion = nil
        try Backup.encode(file, as: .sortedKeys).write(to: copy.url)
        try logbook.delete(entry, in: context)
        try log(on: 1)
        try save(on: 1)
        XCTAssertEqual(try backups.restore(copy, to: baby, in: context).lostPictures, 0)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).last?.photo, photo.full)
    }

    func testARestoredEntryHasItsPictureOrSaysItWasLost() throws {
        let photo = EntryPhoto(full: Data(repeating: 7, count: 3000), thumb: Data([7, 1]))
        let entry = try log(.note, on: 0, note: "rash", photo: photo)
        let copy = try XCTUnwrap(save(on: 0))
        try logbook.delete(entry, in: context)
        XCTAssertEqual(try backups.restore(copy, to: baby, in: context).lostPictures, 0)
        let back = try XCTUnwrap(logbook.entries(for: baby, from: .distantPast, in: context).first)
        XCTAssertEqual(back.photo, photo.full)

        try logbook.delete(back, in: context)
        for name in pictures { try FileManager.default.removeItem(at: copy.url.deletingLastPathComponent().appendingPathComponent(name)) }
        let result = try backups.restore(copy, to: baby, in: context)
        XCTAssertEqual(result.entries, 1)
        XCTAssertEqual(result.lostPictures, 1)
        XCTAssertNil(logbook.entries(for: baby, from: .distantPast, in: context).first?.photo)
    }

    // MARK: Going wrong

    func testAFailedCopyTouchesNothing() throws {
        try log(on: 0)
        // A file where the folder belongs, as a stand-in for a full disk.
        try Data("x".utf8).write(to: root)
        XCTAssertThrowsError(try save(on: 0))
        XCTAssertFalse(context.hasChanges)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 1)
        XCTAssertEqual(copies, [])
    }

    func testADamagedCopyIsRefusedAndAStrangeFileIsLeftAlone() throws {
        try log(on: 0)
        let copy = try XCTUnwrap(save(on: 0))
        let export = copy.url.deletingLastPathComponent().appendingPathComponent("Mina-log.json")
        try Data("mine".utf8).write(to: export)
        try Data(contentsOf: copy.url).prefix(40).write(to: copy.url)
        XCTAssertThrowsError(try backups.restore(copy, to: baby, in: context))
        for index in 1..<40 { try log(on: Double(index)); try save(on: Double(index)) }
        XCTAssertTrue(FileManager.default.fileExists(atPath: export.path))
        XCTAssertEqual(copies.count, 11)
        try backups.deleteAll()
        XCTAssertEqual(copies, [])
        XCTAssertNotNil(try save(on: 40), "the next one starts over")
    }
}
