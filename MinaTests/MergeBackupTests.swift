import CoreData
import XCTest
@testable import Mina

/// The backup of a parent's own log that Mina makes right before a merge
/// removes it. When both phones merge before they hear from each other, each
/// deletes the log the other one moved to, and these are all that is left.
final class MergeBackupTests: XCTestCase {
    /// A parent's phone, with their own log, the one shared with them, and its own backups.
    private struct Phone {
        let persistence = PersistenceController(inMemory: true)
        var backups = AutoBackup(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        var context: NSManagedObjectContext { persistence.container.viewContext }
        var logbook: Logbook { Logbook(persistence: persistence) }
        var babies: [Baby] { get throws { try context.fetch(Baby.request()) } }

        @discardableResult
        func add(_ entries: [Entry], to id: UUID, name: String = "Mina") throws -> Baby {
            let baby = try babies.first { $0.id == id } ?? logbook.createBaby(name: name, birthDate: start, in: context)
            baby.id = id
            for entry in entries {
                var draft = EntryDraft(kind: entry.photo == nil ? .bottle : .milestone, startedAt: start.addingTimeInterval(entry.minute * 60))
                draft.amountML = entry.photo == nil ? 90 : 0
                draft.photo = entry.photo
                try logbook.add(draft, to: baby, in: context).id = entry.id
            }
            try context.save()
            return baby
        }

        func offer(mine: UUID, theirs: UUID) throws -> MergeOffer {
            MergeOffer(local: try XCTUnwrap(babies.first { $0.id == mine }), shared: try XCTUnwrap(babies.first { $0.id == theirs }))
        }

        @discardableResult
        func merge(mine: UUID, theirs: UUID) throws -> Int {
            try offer(mine: mine, theirs: theirs).merge(in: context, logbook: logbook, backups: backups)
        }

        /// What iCloud does once the other phone has deleted a log.
        func lose(_ id: UUID) throws {
            for baby in try babies where baby.id == id { context.delete(baby) }
            try context.save()
        }

        func entries(of id: UUID) throws -> [LogEntry] {
            guard let baby = try babies.first(where: { $0.id == id }) else { return [] }
            let request = LogEntry.request()
            request.predicate = NSPredicate(format: "baby == %@", baby)
            request.sortDescriptors = [NSSortDescriptor(key: "startedAt", ascending: true)]
            return try context.fetch(request)
        }

        /// As the Backups screen does it: the newest of the logs that are gone.
        @discardableResult
        func putBack(into id: UUID) throws -> (entries: Int, lostPictures: Int) {
            let baby = try XCTUnwrap(babies.first { $0.id == id })
            let copy = try XCTUnwrap(backups.copies(notOf: Set(babies.compactMap(\.id))).first)
            return try backups.restore(copy, to: baby, in: context)
        }
    }

    private struct Entry {
        let id = UUID()
        let minute: Double
        var photo: EntryPhoto?
    }

    private static let start = Date(timeIntervalSince1970: 1_780_000_000)
    private let start = MergeBackupTests.start
    private let hers = UUID(), his = UUID()
    private var phones: [Phone] = []

    override func setUp() { phones = [Phone(), Phone()] }

    override func tearDown() {
        for phone in phones { try? FileManager.default.removeItem(at: phone.backups.root) }
        Prefs.selectedBabyID = nil
        Prefs.defaults.removeObject(forKey: "merge.into")
    }

    private func picture(_ byte: UInt8) -> EntryPhoto { EntryPhoto(full: Data(repeating: byte, count: 3000), thumb: Data([byte, 1])) }

    private func ids(_ entries: [LogEntry]) -> [UUID] { entries.compactMap(\.id) }

    // MARK: The whole way

    func testBothMergeBeforeTheySyncAndEachPutsTheirsBack() throws {
        let mine = [Entry(minute: 0), Entry(minute: 20, photo: picture(1)), Entry(minute: 40)]
        let theirs = [Entry(minute: 10), Entry(minute: 30, photo: picture(2))]
        for phone in phones { try phone.add(mine, to: hers); try phone.add(theirs, to: his) }

        XCTAssertEqual(try phones[0].merge(mine: hers, theirs: his), 3)
        XCTAssertEqual(try phones[1].merge(mine: his, theirs: hers), 2)
        try phones[0].lose(his)
        try phones[1].lose(hers)
        for phone in phones { XCTAssertEqual(try phone.babies, [], "both logs are gone") }

        // One of them starts again, shares it, and both put theirs back.
        let again = UUID()
        try phones[0].add([], to: again)
        let first = try phones[0].putBack(into: again)
        XCTAssertEqual(first.entries, 3)
        XCTAssertEqual(first.lostPictures, 0)
        try phones[1].add(mine, to: again)
        let second = try phones[1].putBack(into: again)
        XCTAssertEqual(second.entries, 2)
        XCTAssertEqual(second.lostPictures, 0)
        let all = try phones[1].entries(of: again)
        XCTAssertEqual(ids(all), [mine[0], theirs[0], mine[1], theirs[1], mine[2]].map(\.id))
        XCTAssertEqual(all[3].photo, picture(2).full)
        XCTAssertEqual(try phones[0].entries(of: again)[1].photo, picture(1).full)

        // Once more, to be sure, adds nothing.
        XCTAssertEqual(try phones[1].putBack(into: again).entries, 0)
        XCTAssertEqual(try phones[1].entries(of: again).count, 5)
    }

    /// iCloud brought what the other phone had moved before this one merged.
    func testWhatThePartnerMovedInIsNotDoubledWhenBothPutBack() throws {
        let mine = [Entry(minute: 0)], theirs = [Entry(minute: 10)]
        try phones[0].add(mine + theirs, to: hers)
        try phones[0].add(theirs, to: his)
        try phones[0].merge(mine: hers, theirs: his)
        try phones[0].lose(his)
        try phones[1].add(mine, to: hers)
        try phones[1].add(theirs, to: his)
        try phones[1].merge(mine: his, theirs: hers)
        try phones[1].lose(hers)

        let again = UUID()
        try phones[0].add([], to: again)
        try phones[0].putBack(into: again)
        try phones[1].add(mine + theirs, to: again)
        XCTAssertEqual(try phones[1].putBack(into: again).entries, 0)
        XCTAssertEqual(ids(try phones[0].entries(of: again)), (mine + theirs).map(\.id))
        XCTAssertEqual(ids(try phones[1].entries(of: again)), (mine + theirs).map(\.id))
    }

    // MARK: Every time

    func testConflictingRestoresStopBeforeTheFirstEntryMoves() throws {
        let phone = phones[0]
        let local = try phone.add([Entry(minute: 0)], to: hers)
        try phone.add([], to: his)
        let bottle = try XCTUnwrap(phone.entries(of: hers).first)
        let other = try phone.logbook.restore(DeletedEntry(bottle), to: local, in: phone.context)
        other.amountML = 120
        try phone.context.save()
        XCTAssertThrowsError(try phone.merge(mine: hers, theirs: his)) {
            XCTAssertTrue($0 is Backup.ConflictingEntries)
            XCTAssertTrue($0.localizedDescription.contains("marked entries in History"))
        }
        XCTAssertEqual(try phone.entries(of: hers).map(\.amountML).sorted(), [90, 120])
        XCTAssertEqual(try phone.entries(of: his), [])
        XCTAssertEqual(phone.backups.copies(of: hers), [])
    }

    func testTodaysBackupIsNotEnough() throws {
        let phone = phones[0]
        let log = try phone.add([Entry(minute: 0)], to: hers)
        try phone.add([], to: his)
        XCTAssertNotNil(try phone.backups.save(log, in: phone.context, now: Date.now.addingTimeInterval(-2)))
        let late = Entry(minute: 5)
        try phone.add([late], to: hers)
        try phone.merge(mine: hers, theirs: his)
        let newest = try XCTUnwrap(phone.backups.copies(of: hers).first)
        XCTAssertEqual(newest.entries, 2)
        XCTAssertTrue(try Backup.decode(Data(contentsOf: newest.url)).entries.contains { $0.id == late.id })
    }

    /// Only the log that goes, and as it was: the partner's never stays behind here.
    func testNothingOfThePartnersIsKept() throws {
        let phone = phones[0], mine = Entry(minute: 0)
        try phone.add([mine], to: hers)
        try phone.add([Entry(minute: 10)], to: his)
        try phone.merge(mine: hers, theirs: his)
        XCTAssertEqual(phone.backups.copies(of: his), [])
        let copy = try XCTUnwrap(phone.backups.copies(of: hers).first)
        XCTAssertEqual(try Backup.decode(Data(contentsOf: copy.url)).entries.map(\.id), [mine.id])
    }

    /// The phone's clock was ahead for a while, so all the others look newer.
    func testItIsNotTheOneTooMany() throws {
        let phone = phones[0]
        let log = try phone.add([], to: hers)
        try phone.add([], to: his)
        for day in 1...20 {
            try phone.add([Entry(minute: Double(day))], to: hers)
            try phone.backups.save(log, in: phone.context, now: Date.now.addingTimeInterval(Double(400 + day * 5) * 86_400))
        }
        for entry in try phone.entries(of: hers).dropFirst(3) { phone.context.delete(entry) }
        try phone.context.save()
        let last = ids(try phone.entries(of: hers))
        try phone.merge(mine: hers, theirs: his)
        let copies = phone.backups.copies(notOf: [his])
        XCTAssertLessThanOrEqual(copies.count, AutoBackup.daily + AutoBackup.weekly + 2)
        let copy = try XCTUnwrap(copies.first { $0.entries == 3 })
        XCTAssertEqual(try Backup.decode(Data(contentsOf: copy.url)).entries.map(\.id), last)
    }

    func testAnEmptyLogNeedsNoBackup() throws {
        phones[0].backups.freeSpace = { _ in 0 }
        try phones[0].add([], to: hers)
        try phones[0].add([Entry(minute: 0)], to: his)
        XCTAssertEqual(try phones[0].merge(mine: hers, theirs: his), 0)
        XCTAssertEqual(try phones[0].babies.map(\.id), [his])
        XCTAssertEqual(phones[0].backups.copies(of: hers), [])
    }

    // MARK: When it can't be made

    private func assertStopped(_ free: @escaping (URL) -> Int, moved: Int, _ message: String, line: UInt = #line) throws {
        phones[0] = Phone()
        phones[0].backups.freeSpace = free
        let phone = phones[0], mine = [Entry(minute: 0), Entry(minute: 20, photo: picture(1))]
        try phone.add(mine, to: hers)
        try phone.add([], to: his)
        XCTAssertThrowsError(try phone.merge(mine: hers, theirs: his), message, line: line) { error in
            XCTAssertTrue(error.localizedDescription.contains("Your own log is still here"), error.localizedDescription, line: line)
            XCTAssertTrue(error.localizedDescription.contains("too full"), error.localizedDescription, line: line)
        }
        XCTAssertEqual(ids(try phone.entries(of: hers)), mine.map(\.id), message, line: line)
        XCTAssertEqual(try phone.entries(of: his).count, moved, message, line: line)
        XCTAssertEqual(phone.backups.copies(of: hers), [], message, line: line)

        // With room again it goes through, and doubles nothing.
        phones[0].backups.freeSpace = { _ in 10_000_000_000 }
        XCTAssertEqual(try phones[0].merge(mine: hers, theirs: his), 2 - moved, message, line: line)
        XCTAssertEqual(ids(try phone.entries(of: his)), mine.map(\.id), message, line: line)
        let again = UUID()
        try phone.lose(his)
        try phone.add([], to: again)
        let back = try phones[0].putBack(into: again)
        XCTAssertEqual(back.entries, 2, message, line: line)
        XCTAssertEqual(back.lostPictures, 0, message, line: line)
    }

    func testAFullPhoneStopsBeforeAnythingIsMovedOrRemoved() throws {
        try assertStopped({ _ in AutoBackup.roomForTheLog - 1 }, moved: 0, "full")
    }

    /// There was room when it began. A picture that can't be kept counts: after
    /// this there is no tomorrow to add it.
    func testAPhoneThatFillsUpMeanwhileKeepsTheLog() throws {
        try assertStopped({ _ in AutoBackup.roomForTheLog + 2000 }, moved: 2, "no room for the picture")
    }

    /// The daily backup leaves these out below 500 MB, to add them later.
    func testPicturesAreInItOnAPhoneLowOnStorage() throws {
        phones[0].backups.freeSpace = { _ in AutoBackup.roomForPictures / 2 }
        let phone = phones[0]
        try phone.add([Entry(minute: 0, photo: picture(1))], to: hers)
        try phone.add([], to: his)
        try phone.merge(mine: hers, theirs: his)
        try phone.lose(his)
        let again = UUID()
        try phone.add([], to: again)
        XCTAssertEqual(try phone.putBack(into: again).lostPictures, 0)
        XCTAssertEqual(try phone.entries(of: again).first?.photo, picture(1).full)
    }

    /// Writing takes a moment, and a widget or the watch can log in it.
    func testAFeedLoggedDuringTheBackupMovesToo() throws {
        let phone = phones[0], late = Entry(minute: 5)
        let log = try phone.add([Entry(minute: 0)], to: hers)
        let shared = try phone.add([], to: his)
        var backups = 0
        try phone.logbook.merge(log, into: shared, in: phone.context, beforeRemoval: { _ in
            backups += 1
            if backups == 1 { try phone.add([late], to: self.hers) }
        })
        XCTAssertEqual(try phone.entries(of: his).count, 2)
        XCTAssertEqual(backups, 2, "one with that feed in it as well")
    }

    func testOtherFailuresSayWhy() {
        let words = NotBackedUp(cause: CocoaError(.fileWriteUnknown)).localizedDescription
        XCTAssertTrue(words.contains("Your own log is still here"), words)
        XCTAssertFalse(words.contains("full"), words)
    }
}
