import CoreData
import XCTest
@testable import Mina

/// Two busy years are some 17,000 entries and hundreds of pictures. What Mina
/// does with all of them at once has to fit in the memory iOS gives it.
final class LongLogTests: XCTestCase {
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!

    override func setUp() {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
    }

    override func tearDown() { (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks }

    private func log(_ name: String, pictures: Int, of size: Int = 200_000) throws -> Baby {
        let baby = try logbook.createBaby(name: name, birthDate: start, in: context)
        for index in 0..<pictures {
            var draft = EntryDraft(kind: .note, startedAt: start.addingTimeInterval(Double(index) * 3600))
            draft.note = "\"Smile\" [\(index)],\n\\o/"
            draft.photo = EntryPhoto(full: Data(repeating: UInt8(index), count: size), thumb: Data([1, UInt8(index)]))
            try logbook.add(draft, to: baby, in: context)
        }
        var bottle = EntryDraft(kind: .bottle, startedAt: start.addingTimeInterval(60))
        bottle.amountML = 120
        try logbook.add(bottle, to: baby, in: context)
        return baby
    }

    // MARK: Export everything to a file

    /// All at once, the file took four times what the pictures do.
    func testAnExportHasOnePictureInMemoryAtATime() throws {
        let baby = try log("Mina", pictures: 12)
        var pieces: [Int] = []
        try Backup.export(baby: baby, in: context) { pieces.append($0.count) }
        XCTAssertGreaterThan(pieces.reduce(0, +), 12 * 200_000)
        XCTAssertLessThan(try XCTUnwrap(pieces.max()), 2 * 200_000)
    }

    func testAnExportInPiecesIsTheSameFile() throws {
        for name in ["Mina", "entries", "\"entries\" : [ ]", "Zoë [\"entries\"]"] {
            let baby = try log(name, pictures: 3, of: 40)
            let file = try Backup.decode(Backup.exportData(baby: baby, in: context))
            XCTAssertEqual([file.photoCount, file.photoBytes, file.entries.count], [3, 120, 4], name)
            var whole = try Backup.makeFile(baby: baby, in: context)
            whole.exportedAt = file.exportedAt
            // Encoded and read once more, as a date in a file has no fractions of a second.
            whole = try Backup.decode(Backup.encode(whole, as: .sortedKeys))
            XCTAssertEqual(try Backup.encode(file, as: .sortedKeys), try Backup.encode(whole, as: .sortedKeys), name)
        }
    }

    func testAnEmptyLogIsStillABackup() throws {
        let baby = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        let file = try Backup.decode(Backup.exportData(baby: baby, in: context))
        XCTAssertEqual(file.babyName, "Mina")
        XCTAssertEqual([file.photoCount, file.photoBytes, file.entries.count], [0, 0, 0])
    }

    func testAnExportReplacesTheLastOneOnlyWhenItIsWhole() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Mina-log.json"), old = Data("old".utf8)
        try old.write(to: url)
        let baby = try log("Mina", pictures: 2)
        // A folder where it writes, so that it can't.
        try FileManager.default.createDirectory(at: url.appendingPathExtension("part"), withIntermediateDirectories: true)
        XCTAssertThrowsError(try Backup.export(baby: baby, in: context, to: url))
        XCTAssertEqual(try Data(contentsOf: url), old)

        let size = try Backup.export(baby: baby, in: context, to: url)
        XCTAssertEqual(try Data(contentsOf: url).count, size)
        XCTAssertEqual(try Backup.decode(Data(contentsOf: url)).entries.count, 3)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["Mina-log.json"])
    }

    // MARK: After every entry

    /// Each visit is looked up in the whole log. At two years nearly all are past.
    func testOnlyVisitsStillAheadAreLookedUp() throws {
        let birthday = try XCTUnwrap(Calendar.current.date(byAdding: .month, value: -25, to: .now))
        XCTAssertEqual(CareSchedule.upcoming(birthDate: birthday).map(\.item.id), ["checkup-30m", "checkup-36m"])
        let newborn = CareSchedule.upcoming(birthDate: .now)
        XCTAssertEqual(newborn.map(\.item.id), CareSchedule.items.dropFirst().map(\.id))
        for (item, fire) in newborn { XCTAssertEqual(CareSchedule.reminderDate(for: item, birthDate: .now), fire) }
    }

    /// Nursing told to Siri on 1.1.1 was never a timer. There can be hundreds of
    /// them, and each had the Lock Screen looked at when the first real one ended.
    func testOnlyTimersAreSaidToHaveEnded() throws {
        let baby = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        for index in 0..<5 {
            let old = try logbook.add(EntryDraft(kind: .nursing, startedAt: start.addingTimeInterval(Double(index) * 3600)), to: baby, in: context)
            old.endedAt = nil
        }
        try context.save()
        let timer = try logbook.startNursing(side: .left, for: baby, at: start.addingTimeInterval(86_400), in: context)
        var ended: [UUID] = []
        Logbook.timerChanged = { if $1 { ended.append($0.id) } }
        try logbook.endNursing(timer, at: start.addingTimeInterval(87_000), in: context)
        XCTAssertEqual(ended, [timer.id])
        XCTAssertTrue(logbook.entries(for: baby, from: .distantPast, in: context).allSatisfy { $0.endedAt != nil })
    }
}
