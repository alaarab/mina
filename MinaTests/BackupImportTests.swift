import CoreData
import XCTest
@testable import Mina

/// Files a parent can really end up importing: an old one, the wrong baby's,
/// one with an entry in it twice, and a download that stopped halfway.
final class BackupImportTests: XCTestCase {
    private var persistence: PersistenceController!
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = persistence.container.viewContext
        baby = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
    }

    func testImportReportsEachChangedIDOnceAndKeepsTheLog() throws {
        var draft = EntryDraft(kind: .bottle, startedAt: start)
        draft.amountML = 80
        try logbook.add(draft, to: baby, in: context)
        var file = try Backup.makeFile(baby: baby, in: context)
        XCTAssertEqual(try Backup.importMessage(file, into: baby, in: context), "Nothing new in that file.")
        file.entries[0].amountML = 90
        let duplicate = file.entries[0]
        file.entries.append(duplicate)
        XCTAssertEqual(try Backup.importMessage(file, into: baby, in: context), "1 entry differs. Kept the version in the log.")
        XCTAssertEqual(inLog().map(\.amountML), [80])
    }

    func testConflictingCopiesOfANewEntryStopTheWholeImport() throws {
        var file = try Backup.decode(Data(version1.utf8))
        var other = file.entries[0]
        other.amountML += 10
        file.entries.append(other)
        XCTAssertThrowsError(try Backup.importMessage(file, into: baby, in: context)) {
            XCTAssertTrue($0 is Backup.ConflictingEntries)
            XCTAssertTrue($0.localizedDescription.contains("backup"))
            XCTAssertFalse($0.localizedDescription.contains("History"))
        }
        XCTAssertTrue(inLog().isEmpty)
    }

    func testStreamingImportChecksTheFullPhotosOfRepeatedIDs() throws {
        var file = try Backup.decode(Data(version1.utf8))
        file.entries[0].photo = Data([1])
        var other = file.entries[0]
        other.photo = Data([2])
        file.entries.append(other)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(file)
        XCTAssertThrowsError(try Backup.importData(data, into: baby, in: context)) {
            XCTAssertTrue($0 is Backup.ConflictingEntries)
            XCTAssertTrue($0.localizedDescription.contains("backup"))
            XCTAssertFalse($0.localizedDescription.contains("History"))
        }
        XCTAssertTrue(inLog().isEmpty)
    }

    /// As 1.0.0 wrote it, before photos.
    private let version1 = """
    {
      "app" : "Mina",
      "babyName" : "Mina",
      "birthDate" : "2026-05-20T07:00:00Z",
      "entries" : [
        { "amountML" : 118.294, "headCM" : 0, "id" : "0F6E0C0A-2B1B-4C43-9A5B-1D8D6D0C8E11", "kind" : "bottle", "lengthCM" : 0,
          "loggedBy" : "Mom", "startedAt" : "2026-05-28T20:26:40Z", "temperatureC" : 0, "weightGrams" : 0 },
        { "amountML" : 0, "endedAt" : "2026-05-28T22:00:00Z", "headCM" : 0, "id" : "7B1C9A52-6D7E-4B57-8B0E-0E3B7F0E4C22", "kind" : "sleep",
          "lengthCM" : 0, "startedAt" : "2026-05-28T21:00:00Z", "temperatureC" : 0, "weightGrams" : 0 }
      ],
      "exportedAt" : "2026-05-29T00:00:00Z",
      "version" : 1
    }
    """

    private func inLog() -> [LogEntry] { logbook.entries(for: baby, from: .distantPast, in: context) }

    func testABackupFromTheFirstReleaseImports() throws {
        XCTAssertEqual(try Backup.importData(Data(version1.utf8), into: baby, in: context), 2)
        let entries = inLog()
        XCTAssertEqual(entries.map(\.kind), [.sleep, .bottle])
        XCTAssertEqual(entries.first?.duration(), 3600)
        XCTAssertEqual(entries.last?.amountML ?? 0, 118.294, accuracy: 0.001)
        XCTAssertEqual(entries.last?.loggedBy, "Mom")
    }

    func testEveryKindSurvivesARoundTrip() throws {
        for (index, kind) in EntryKind.allCases.enumerated() {
            var draft = EntryDraft(kind: kind, startedAt: start.addingTimeInterval(Double(index) * 600))
            draft.endedAt = kind.isTimed ? draft.startedAt.addingTimeInterval(300) : nil
            draft.amountML = kind == .stash ? -45.5 : 90.25
            draft.side = .right; draft.diaper = .both
            draft.weightGrams = 3400.5; draft.lengthCM = 51.2; draft.headCM = 35.1; draft.temperatureC = 37.4
            draft.label = kind == .solid ? SolidMetadata.encode(food: "Oats", allergens: ["Milk", "Wheat"]) : "Label \(index)"
            draft.note = "Line one\nline \"two\", é 😴"; draft.loggedBy = "Mom"
            try logbook.add(draft, to: baby, in: context)
        }
        let future = try logbook.add(EntryDraft(kind: .note, startedAt: start), to: baby, in: context)
        future.kindRaw = "swim"  // logged by a version newer than this one
        try context.save()

        let other = PersistenceController(inMemory: true)
        let target = try Logbook(persistence: other).createBaby(name: "Mina", birthDate: start, in: other.container.viewContext)
        let data = try Backup.exportData(baby: baby, in: context)
        XCTAssertEqual(try Backup.importData(data, into: target, in: other.container.viewContext), EntryKind.allCases.count + 1)
        func rows(_ baby: Baby, _ context: NSManagedObjectContext) throws -> Set<String> {
            Set(try Backup.makeFile(baby: baby, in: context).entries.map { entry in
                var entry = entry
                entry.createdAt = nil  // written to the second
                return "\(entry)"
            })
        }
        XCTAssertEqual(try rows(target, other.container.viewContext), try rows(baby, context))
        XCTAssertTrue(try Backup.makeFile(baby: target, in: other.container.viewContext).entries.contains { $0.kind == "swim" })
    }

    func testAThumbnailOnItsOwnSurvivesImportUntilThePictureArrives() throws {
        let thumb = Data([1, 2]), full = Data([1, 2, 3, 4])
        let entry = try logbook.add(EntryDraft(kind: .note, startedAt: start), to: baby, in: context)
        entry.photoThumb = thumb
        try context.save()
        let data = try Backup.exportData(baby: baby, in: context)
        try logbook.delete(entry, in: context)
        XCTAssertEqual(try Backup.importData(data, into: baby, in: context), 1)
        let back = try XCTUnwrap(inLog().first)
        XCTAssertNil(back.photo)
        XCTAssertEqual(back.photoThumb, thumb)
        XCTAssertTrue(back.hasPhoto)
        XCTAssertEqual(try context.fetch(Moments.request(for: baby)).map(\.objectID), [back.objectID])
        XCTAssertEqual(EntryDraft(entry: back).photo?.full, thumb)
        let exported = try Backup.decode(Backup.exportData(baby: baby, in: context))
        XCTAssertNil(exported.entries.first?.photo)
        XCTAssertEqual(exported.entries.first?.photoThumb, thumb)
        XCTAssertNil(exported.entries.first?.photoVersion)

        back.photo = full
        try context.save()
        XCTAssertEqual(EntryDraft(entry: back).photo?.full, full)
        XCTAssertEqual(try Backup.decode(Backup.exportData(baby: baby, in: context)).entries.first?.photo, full)
    }

    func testUndoAfterAnImportLeavesTheImportedEntriesAlone() throws {
        try Backup.importData(Data(version1.utf8), into: baby, in: context)
        XCTAssertNil(try logbook.undoLastEntry(for: baby, in: context), "nothing was just logged")
        try logbook.add(EntryDraft(kind: .bath), to: baby, in: context)
        XCTAssertEqual(try logbook.undoLastEntry(for: baby, in: context)?.kind, .bath)
        XCTAssertEqual(inLog().count, 2)
    }

    func testAFreshExportIsNotWhatThisPhoneJustLogged() throws {
        let now = Date.now
        var draft = EntryDraft(kind: .diaper)
        draft.loggedBy = ""
        let original = try logbook.add(draft, to: baby, in: context)
        let file = try Backup.exportData(baby: baby, in: context)
        try logbook.delete(original, in: context)

        let olivia = try logbook.createBaby(name: "Olivia", birthDate: start, in: context)
        try logbook.add(EntryDraft(kind: .bath), to: olivia, in: context).createdAt = now - 120
        try context.save()
        SpokenStop.remember(at: now - 60, for: baby)
        defer { SpokenStop.remember(at: .distantPast) }
        XCTAssertEqual(try Backup.importData(file, into: baby, in: context), 1)
        XCTAssertEqual(UndoLastEntryIntent.lastLoggedBabyID(in: context), olivia.id)
        XCTAssertTrue(SpokenStop.wasLast(in: context))
        XCTAssertNil(try logbook.undoLastEntry(for: baby, in: context))
        XCTAssertEqual(inLog().map(\.kind), [.diaper])
        XCTAssertEqual(try logbook.undoLastEntry(for: olivia, in: context)?.kind, .bath)
        XCTAssertNil(UndoLastEntryIntent.lastLoggedBabyID(in: context))
    }

    func testANewerImportDoesNotHideTheTapThatCanBeUndone() throws {
        let local = try logbook.add(EntryDraft(kind: .bottle), to: baby, in: context)
        var file = try Backup.makeFile(baby: baby, in: context)
        file.entries[0].id = UUID()
        file.entries[0].loggedBy = nil
        local.createdAt = Date.now - 60
        try context.save()
        try Backup.add(file, to: baby, in: context)
        let tapped = local.id
        XCTAssertEqual(try logbook.undoLastEntry(for: baby, in: context)?.id, tapped)
        XCTAssertEqual(inLog().compactMap(\.id), [file.entries[0].id])
        XCTAssertEqual(inLog().first?.createdAt, file.entries[0].createdAt)
    }

    func testAnEntryListedTwiceIsAddedOnce() throws {
        try logbook.add(EntryDraft(kind: .diaper, startedAt: start), to: baby, in: context)
        var file = try Backup.makeFile(baby: baby, in: context)
        file.entries[0].id = UUID()
        let duplicate = file.entries[0]
        file.entries.append(duplicate)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        XCTAssertEqual(try Backup.importData(encoder.encode(file), into: baby, in: context), 1)
        XCTAssertEqual(inLog().count, 2)
    }

    func testAnotherBabysBackupIsRefused() throws {
        let olivia = try logbook.createBaby(name: "Olivia", birthDate: start, in: context)
        XCTAssertThrowsError(try Backup.importData(Data(version1.utf8), into: olivia, in: context)) { error in
            XCTAssertTrue(error.localizedDescription.contains("Mina's backup"), error.localizedDescription)
        }
        XCTAssertTrue(logbook.entries(for: olivia, from: .distantPast, in: context).isEmpty)
        // Renamed since the export: no other baby here answers to it, so it goes in.
        baby.name = "Mina Rose"
        XCTAssertEqual(try Backup.importData(Data(version1.utf8), into: baby, in: context), 2)
    }

    func testAFileCutShortSaysSoAndAddsNothing() throws {
        for data in [Data(version1.utf8.prefix(400)), Data("[1, 2]".utf8), Data()] {
            XCTAssertThrowsError(try Backup.importData(data, into: baby, in: context)) { error in
                XCTAssertTrue(error.localizedDescription.contains("Mina backup"), error.localizedDescription)
            }
        }
        XCTAssertTrue(inLog().isEmpty)
    }
}
