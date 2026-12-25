import CoreData
import XCTest
@testable import Mina

/// Sam's log is put back from a backup that has the shifts in it: Sam's by day,
/// Kim's at night. Kim's phone doesn't have the log yet.
final class ShiftsInBackupTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var baby: Baby!
    private let sams = ShiftBlock(name: "Sam", deviceID: Prefs.deviceID, startMinute: 360, endMinute: 1320)
    private let kims = ShiftBlock(name: "Kim", deviceID: "kims-phone", startMinute: 1320, endMinute: 360)
    private let night = Calendar.current.date(bySettingHour: 2, minute: 0, second: 0, of: .now)!

    override func setUpWithError() throws {
        Prefs.defaults.set("Sam", forKey: Prefs.nameKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
    }

    override func tearDown() {
        for key in [Prefs.nameKey, "shifts.fromBackup"] { Prefs.defaults.removeObject(forKey: key) }
        (baby, logbook) = (nil, nil)
    }

    private func log(_ name: String, on phone: String, for baby: Baby) throws {
        var draft = EntryDraft(kind: .diaper)
        draft.loggedBy = name
        try logbook.add(draft, to: baby, in: context).deviceID = phone
        try context.save()
    }

    /// The whole log as a file, and a new one that has only what was in it.
    private func putBack(_ blocks: [ShiftBlock]) throws -> (file: Data, log: Baby) {
        try log("Sam", on: Prefs.deviceID, for: baby)
        try log("Kim", on: "kims-phone", for: baby)
        try Shifts.save(blocks, to: baby, in: context, checking: { _ in })
        let file = try Backup.exportData(baby: baby, in: context)
        context.delete(baby)
        try context.save()
        let new = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
        XCTAssertEqual(try Backup.importData(file, into: new, in: context), 2)
        return (file, new)
    }

    // MARK: The file

    func testAFileHasThemAndOneWithoutIsAsBefore() throws {
        try log("Sam", on: Prefs.deviceID, for: baby)
        XCTAssertFalse(String(decoding: try Backup.exportData(baby: baby, in: context), as: UTF8.self).contains("shifts"))
        try Shifts.save([sams, kims], to: baby, in: context, checking: { _ in })
        let data = try Backup.exportData(baby: baby, in: context)
        XCTAssertEqual(try Backup.decode(data).shifts, [sams, kims])
        let read = try Backup.read(size: data.count) { data.subdata(in: $0) }
        XCTAssertEqual(read.shifts, [sams, kims], "one that a parent picks is read entry by entry")
        XCTAssertEqual(read.entries.count, 1)
        XCTAssertEqual(try Backup.makeFile(baby: baby, in: context).shifts, [sams, kims], "and the copy of every day")

        /// 1.1.1's decoder names each key it wants, and this isn't one of them.
        struct File111: Decodable { var version: Int, app: String, exportedAt: Date, babyName: String, photoCount: Int, photoBytes: Int, entries: [Entry] }
        struct Entry: Decodable { var id: UUID, kind: String, startedAt: Date, amountML: Double }
        let old = JSONDecoder()
        old.dateDecodingStrategy = .iso8601
        XCTAssertEqual(try old.decode(File111.self, from: data).entries.count, 1)
    }

    /// From a later version, or changed by hand.
    func testShiftsThatCantBeReadDontCostTheEntries() throws {
        for shifts in [#"[{"who":"Kim"}]"#, #""none""#, "null", #"[{"id":"0F6E0C0A-2B1B-4C43-9A5B-1D8D6D0C8E12","name":"Sam","startMinute":-5,"endMinute":9000}]"#] {
            let new = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
            let file = #"{"babyName":"Mina","shifts":\#(shifts),"entries":[{"id":"\#(UUID())","kind":"diaper","startedAt":"2026-05-29T00:00:00Z","amountML":0,"weightGrams":0,"lengthCM":0,"headCM":0,"temperatureC":0}]}"#
            XCTAssertEqual(try Backup.importData(Data(file.utf8), into: new, in: context), 1, shifts)
            XCTAssertNil(ShiftsFromBackup.offer(for: new, in: context), shifts)
        }
    }

    // MARK: Putting them back

    func testThisPhoneKeepsRingingUntilKimHasTheLog() throws {
        let new = try putBack([sams, kims]).log
        XCTAssertEqual(Shifts.blocks(for: new), [], "nobody has said so yet")
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: new, at: night), "Kim's phone has nothing to ring for")
        XCTAssertEqual(ShiftsFromBackup.offer(for: new, in: context), .waiting(for: ["Kim"]))

        try log("Kim", on: "kims-new-phone", for: new)
        XCTAssertEqual(ShiftsFromBackup.offer(for: new, in: context), .ready([sams, kims]))
        XCTAssertTrue(Shifts.thisPhoneIsOn(for: new, at: night), "an offer changes nothing")

        try Shifts.save([sams, kims], to: new, in: context, checking: { _ in })
        XCTAssertEqual(Shifts.blocks(for: new).map(\.deviceID), [Prefs.deviceID, "kims-new-phone"], "tied to the phone she has now")
        XCTAssertFalse(Shifts.thisPhoneIsOn(for: new, at: night))
        XCTAssertNil(ShiftsFromBackup.offer(for: new, in: context))
    }

    /// The first screen, with an automatic backup of a log that is gone.
    func testALostLogSaysWhetherItHasShifts() throws {
        var backups = AutoBackup(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        backups.freeSpace = { _ in 10_000_000_000 }
        defer { try? FileManager.default.removeItem(at: backups.root); Prefs.selectedBabyID = nil; Prefs.defaults.removeObject(forKey: "merge.into") }
        try log("Kim", on: "kims-phone", for: baby)
        try Shifts.save([sams, kims], to: baby, in: context, checking: { _ in })
        try backups.save(baby, in: context, isLast: true)
        context.delete(baby)
        try context.save()

        let lost = backups.lostLogs()
        XCTAssertEqual(lost.map(\.hasShifts), [true])
        XCTAssertTrue(LostLogWords.explanation(.ready, hasShifts: true).contains("Your old shifts are offered there"))
        XCTAssertTrue(LostLogWords.explanation(.ready, hasShifts: false).contains("Shifts and sharing aren't in the backup"))
        XCTAssertEqual(lost.map { backups.hasShifts($0.copy) }, [true])
        for words in [LostLogWords.question(lost[0], besides: "Ada", canAdd: false), LostLogWords.back(lost[0])] {
            XCTAssertTrue(words.contains("Goals you changed and sharing aren't in a backup. Her old shifts are offered in Settings, under Shifts"), words)
        }
        XCTAssertNil(try backups.putBack(lost, logbook: logbook, in: context))
        baby = try XCTUnwrap(try context.fetch(Baby.request()).first)
        XCTAssertEqual(Shifts.blocks(for: baby), [])
        XCTAssertEqual(ShiftsFromBackup.offer(for: baby, in: context), .waiting(for: ["Kim"]))
    }

    func testTheyDontComeBackTwice() throws {
        let (file, new) = try putBack([sams])
        XCTAssertEqual(ShiftsFromBackup.offer(for: new, in: context), .ready([sams]))
        try Shifts.save([sams], to: new, in: context, checking: { _ in })
        try Shifts.save([], to: new, in: context, checking: { _ in })
        XCTAssertNil(ShiftsFromBackup.offer(for: new, in: context), "used, and cleared since")
        XCTAssertEqual(try Backup.importData(file, into: new, in: context), 0)
        for entry in logbook.entries(for: new, from: .distantPast, in: context).prefix(1) { try logbook.delete(entry, in: context) }
        XCTAssertEqual(try Backup.importData(file, into: new, in: context), 1)
        XCTAssertNil(ShiftsFromBackup.offer(for: new, in: context), "one entry was missing, not the shifts")
    }

    /// Kim's phone made a plan before anyone looked here.
    func testAPlanMadeMeanwhileTakesTheirPlace() throws {
        let new = try putBack([sams, kims]).log
        try log("Kim", on: "kims-phone", for: new)
        new.shiftsJSON = String(decoding: try JSONEncoder().encode([kims]), as: UTF8.self)
        XCTAssertNil(ShiftsFromBackup.offer(for: new, in: context))
    }

    /// Two phones without a name: only the phone tells them apart.
    func testAPartnerWithoutAName() throws {
        let theirs = ShiftBlock(name: Shifts.unnamed, deviceID: "kims-phone", startMinute: 1320, endMinute: 360)
        let new = try putBack([sams, theirs]).log
        XCTAssertEqual(ShiftsFromBackup.offer(for: new, in: context), .waiting(for: [""]))
        XCTAssertTrue(ShiftsFromBackup.waiting(for: [""], baby: new).contains("once your partner has logged something in Mina's log"))
        XCTAssertTrue(ShiftsFromBackup.line(theirs, for: new).hasSuffix(", your partner"))
        try log("", on: "kims-phone", for: new)
        XCTAssertEqual(ShiftsFromBackup.offer(for: new, in: context), .ready([sams, theirs]))
    }
}
