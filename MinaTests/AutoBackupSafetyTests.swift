import CoreData
import UIKit
import XCTest
@testable import Mina

/// What an automatic copy must not do to the phone it is made on: fill it up,
/// run while a parent is logging, or bring back a timer that is long over.
final class AutoBackupSafetyTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var backups: AutoBackup!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        backups = AutoBackup(root: root())
    }

    override func tearDown() {
        backups = nil
        baby = nil
        logbook = nil
    }

    private func root(in folder: URL = FileManager.default.temporaryDirectory) -> URL {
        let root = folder.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return root
    }

    private func day(_ days: Double) -> Date { start.addingTimeInterval(days * 86_400) }

    private func files(_ type: String = "") -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: backups.root.appendingPathComponent(baby.id!.uuidString).path)) ?? []).filter { $0.hasSuffix(type) }.sorted()
    }

    private func addPicture(_ byte: UInt8, bytes: Int = 50_000) throws {
        var draft = EntryDraft(kind: .note, startedAt: start.addingTimeInterval(Double(byte) * 60))
        draft.photo = EntryPhoto(full: Data(repeating: byte, count: bytes), thumb: Data([byte, 1]))
        try logbook.add(draft, to: baby, in: context)
    }

    // MARK: A phone that is nearly full

    func testLowOnStorageTheEntriesAreKeptAndThePicturesWaitForRoom() throws {
        for byte in 1...3 { try addPicture(UInt8(byte)) }
        backups.freeSpace = { _ in AutoBackup.roomForPictures - 1 }
        XCTAssertEqual(try backups.save(baby, in: context, now: day(0))?.entries, 3)
        XCTAssertEqual(files("jpg"), [])
        XCTAssertNotNil(backups.shortage)

        // There is room for two of them, and nothing was logged since.
        backups.freeSpace = { _ in AutoBackup.roomForPictures + 120_000 }
        XCTAssertNil(try backups.save(baby, in: context, now: day(1)))
        XCTAssertEqual(files("jpg").count, 2)
        XCTAssertEqual(files("json").count, 1)
        XCTAssertNil(backups.shortage)
        backups.freeSpace = { _ in .max }
        XCTAssertNil(try backups.save(baby, in: context, now: day(2)))
        XCTAssertEqual(files("jpg").count, 3)
    }

    func testAlmostFullThereIsNoNewCopyAndTheOldOnesStay() throws {
        try addPicture(1)
        backups.freeSpace = { _ in .max }
        try backups.save(baby, in: context, now: day(0))
        let before = files()
        XCTAssertEqual(before.count, 2)

        try addPicture(2)
        backups.freeSpace = { _ in AutoBackup.roomForTheLog + 100 }
        XCTAssertThrowsError(try backups.save(baby, in: context, now: day(1)), "the copy itself takes more than the 100 bytes to spare")
        XCTAssertEqual(files(), before)
        XCTAssertNotNil(backups.shortage?.range(of: "low on storage"))
        backups.freeSpace = { _ in AutoBackup.roomForTheLog - 1 }
        XCTAssertNotNil(backups.shortage?.range(of: "almost full"))
    }

    /// Before the first copy its folder isn't there, and that is not a full phone.
    func testFreeSpaceIsKnownBeforeTheFirstCopy() {
        XCTAssertFalse(FileManager.default.fileExists(atPath: backups.root.path))
        XCTAssertGreaterThan(backups.freeSpace(backups.root), 0)
    }

    /// The phone fills up in between, so the write itself fails. Needs a disk a
    /// test can fill: the one in the Linux container, not a simulator's.
    func testAWriteThatRunsOutOfSpaceLeavesNothingHalfDone() throws {
        let small = URL(fileURLWithPath: "/dev/shm")
        guard FileManager.default.fileExists(atPath: small.path) else { throw XCTSkip("needs a small disk") }
        func spare() throws -> Int { try XCTUnwrap(FileManager.default.attributesOfFileSystem(forPath: small.path)[.systemFreeSize] as? NSNumber).intValue }
        // Another run of the tests in the same container fills it too.
        let turn = open(small.appendingPathComponent("mina-tests.lock").path, O_CREAT | O_RDWR, 0o644)
        defer { close(turn) }
        XCTAssertEqual(flock(turn, LOCK_EX), 0)
        guard try (4_000_000..<200_000_000).contains(spare()) else { throw XCTSkip("needs a small disk") }
        backups = AutoBackup(root: root(in: small))
        backups.freeSpace = { _ in .max }
        try addPicture(1)
        try backups.save(baby, in: context, now: day(0))
        let before = files()
        XCTAssertEqual(before.count, 2)
        let old = try XCTUnwrap(backups.copies(of: baby.id!).first), saved = try Data(contentsOf: old.url)
        for index in 0..<400 { try logbook.add(EntryDraft(kind: .bottle, startedAt: start.addingTimeInterval(Double(index) * 600)), to: baby, in: context, save: false) }
        try context.save()
        try addPicture(2, bytes: 900_000)

        let filler = small.appendingPathComponent("filler-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: filler) }
        // No room for the entries, about 100 KB.
        try Data(count: spare() - 40_000).write(to: filler)
        XCTAssertThrowsError(try backups.save(baby, in: context, now: day(1)))
        XCTAssertEqual(files(), before)
        XCTAssertEqual(try Data(contentsOf: old.url), saved)

        // Room for them, not for the new picture.
        try FileManager.default.removeItem(at: filler)
        try Data(count: spare() - 500_000).write(to: filler)
        XCTAssertEqual(try backups.save(baby, in: context, now: day(1))?.entries, 402)
        XCTAssertEqual(files("json").count, 2)
        XCTAssertEqual(files("jpg"), before.filter { $0.hasSuffix("jpg") })
        XCTAssertEqual(files().count, 3, "nothing else is left lying about")
    }

    // MARK: Timers

    /// The day's copy is often made at 3 AM with a timer going. In the morning
    /// the log is lost and the copy goes back in.
    func testATimerThatWasGoingInACopyIsNotGoingAgain() throws {
        try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        try logbook.startSleep(for: baby, at: start.addingTimeInterval(1800), in: context)
        let copy = try XCTUnwrap(backups.save(baby, in: context, now: start.addingTimeInterval(1900)))
        for entry in logbook.entries(for: baby, from: .distantPast, in: context) { try logbook.delete(entry, in: context) }

        XCTAssertEqual(try backups.restore(copy, to: baby, in: context).entries, 2)
        XCTAssertNil(logbook.ongoingSleep(for: baby, in: context), "Today says she has been asleep since 3 AM")
        XCTAssertNil(logbook.ongoingNursing(for: baby, in: context), "and nursing")
        let entries = logbook.entries(for: baby, from: .distantPast, in: context)
        let sleep = try XCTUnwrap(entries.first { $0.kind == .sleep }), nursing = try XCTUnwrap(entries.first { $0.kind == .nursing })
        XCTAssertEqual(sleep.endedAt, copy.date, "she slept at least until the copy")
        XCTAssertEqual(nursing.endedAt, copy.date)
        XCTAssertEqual(nursing.label, "left 31m", "not the timer's own notes")
    }

    /// One left on for days before the copy was made isn't days of sleep.
    func testATimerForgottenBeforeTheCopyIsNotCountedUpToIt() throws {
        try logbook.startSleep(for: baby, at: start, in: context)
        let copy = try XCTUnwrap(backups.save(baby, in: context, now: day(3)))
        for entry in logbook.entries(for: baby, from: .distantPast, in: context) { try logbook.delete(entry, in: context) }
        XCTAssertEqual(try backups.restore(copy, to: baby, in: context).entries, 1)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).first?.endedAt, start)
    }

    // MARK: When

    /// The copies can't be read while the phone is locked, and it often is by
    /// the time the 15 seconds are over. The link stands for such a file.
    func testACopyThatCannotBeReadNowIsNotAChangedLog() throws {
        try logbook.add(EntryDraft(kind: .bottle, startedAt: start), to: baby, in: context)
        let copy = try XCTUnwrap(backups.save(baby, in: context, now: start))
        try FileManager.default.removeItem(at: copy.url)
        try FileManager.default.createSymbolicLink(at: copy.url, withDestinationURL: copy.url.appendingPathExtension("locked"))
        XCTAssertThrowsError(try backups.save(baby, in: context, now: day(1)))
        XCTAssertEqual(backups.copies(of: baby.id!).count, 1, "nothing was logged since")
    }

    /// One file that never opens again must not end the backups for good.
    func testADamagedNewestCopyDoesNotStopTheNextOne() throws {
        for index in 0..<2 {
            try logbook.add(EntryDraft(kind: .bottle, startedAt: day(Double(index))), to: baby, in: context)
            try backups.save(baby, in: context, now: day(Double(index)))
        }
        let newest = try XCTUnwrap(backups.copies(of: baby.id!).first)
        try FileManager.default.removeItem(at: newest.url)
        try FileManager.default.createSymbolicLink(at: newest.url, withDestinationURL: newest.url.appendingPathExtension("gone"))
        XCTAssertEqual(try backups.save(baby, in: context, now: day(2))?.entries, 2)
    }

    /// Opened, put away after three seconds and opened again an hour later: the
    /// first wait is over at once, and must not start a copy.
    func testAWaitFromAnEarlierOpeningStartsNothing() async {
        let first = await AutoBackup.opened()
        let second = await AutoBackup.opened()
        let isFirstOpen = await AutoBackup.isStillOpen(first, after: .zero)
        XCTAssertFalse(isFirstOpen)
        let isSecondOpen = await AutoBackup.isStillOpen(second, after: .zero)
        let isActive = await MainActor.run { UIApplication.shared.applicationState == .active }
        XCTAssertEqual(isSecondOpen, isActive)
    }
}
