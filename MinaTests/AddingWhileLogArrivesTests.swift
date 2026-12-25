import CloudKit
import CoreData
import XCTest
@testable import Mina

/// While iCloud is bringing a parent's own log back, half of it is missing: just
/// when they import a file or open the automatic backups. Those add what isn't
/// there yet, and then iCloud adds it as well.
final class AddingWhileLogArrivesTests: XCTestCase {
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var ada: Baby!

    override func setUpWithError() throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        forget()
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        ada = try logbook.createBaby(name: "Ada", birthDate: start, in: context)
    }

    override func tearDown() {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks
        forget()
    }

    private func forget() {
        OwnLog.latest = nil
        Prefs.defaults.removeObject(forKey: Prefs.ownLogArrivingKey)
    }

    private func file(_ name: String = "Ada", entries: Int) -> Backup.File {
        Backup.File(babyName: name, birthDate: start, entries: (0..<entries).map {
            Backup.Entry(id: UUID(), kind: "bottle", startedAt: start.addingTimeInterval(Double($0) * 3600), amountML: 90, weightGrams: 0, lengthCM: 0, headCM: 0, temperatureC: 0)
        })
    }

    func testWithoutAnAccountNothingIsOnItsWay() {
        Prefs.defaults.set(true, forKey: Prefs.ownLogArrivingKey)   // a new phone
        XCTAssertTrue(OwnLog.mayStillCome(.available, at: start))
        XCTAssertTrue(OwnLog.mayStillCome(.couldNotDetermine, at: start))
        XCTAssertFalse(OwnLog.mayStillCome(.noAccount, at: start))
        XCTAssertFalse(OwnLog.mayStillCome(.restricted, at: start))
        forget()
        XCTAssertFalse(OwnLog.mayStillCome(.available, at: start), "launched as on any other day")
    }

    /// What the question is for. CloudKit doesn't go by an entry's id, so iCloud's come on top.
    func testAFileImportedBeforeICloudIsDoneIsThereTwice() throws {
        let file = file(entries: 4)
        XCTAssertEqual(try Backup.add(file, to: ada, in: context), 4)
        for entry in file.entries.suffix(3) {
            let theirs = try logbook.add(EntryDraft(kind: .bottle, startedAt: entry.startedAt), to: ada, in: context, save: false)
            theirs.id = entry.id
        }
        try Logbook.commit(context)
        XCTAssertEqual(logbook.entries(for: ada, from: .distantPast, in: context).count, 7)
    }

    func testAnImportAsksToWaitForICloud() throws {
        let hers = file(entries: 2)
        XCTAssertNil(try ImportQuestion(hers, into: ada, in: context))
        let question = try XCTUnwrap(ImportQuestion(hers, into: ada, in: context, isArriving: true))
        XCTAssertTrue(question.text.contains("twice"), question.text)
        XCTAssertEqual(question.file.entries.count, 2)
        // For another child it says both.
        let mixed = try XCTUnwrap(ImportQuestion(file("Bea", entries: 2), into: ada, in: context, isArriving: true))
        XCTAssertEqual(mixed.title, "Import Bea's file into Ada's log?")
        XCTAssertTrue(mixed.text.contains("twice") && mixed.text.contains("can't be separated"), mixed.text)
    }

    func testNothingIsAskedWhenTheFileAddsNothingOrIsRefused() throws {
        let hers = file(entries: 2)
        try Backup.add(hers, to: ada, in: context)
        XCTAssertNil(try ImportQuestion(hers, into: ada, in: context, isArriving: true))
        _ = try logbook.createBaby(name: "Bea", birthDate: start, in: context)
        XCTAssertNil(try ImportQuestion(file("Bea", entries: 2), into: ada, in: context, isArriving: true))
    }

    /// Half her log is missing then, which is just when a parent opens the backups.
    func testPuttingABackupBackWarnsToo() throws {
        let missing = file(entries: 3)
        XCTAssertFalse(try XCTUnwrap(AutoBackupWords.question(missing, for: "Ada")).contains("twice"))
        XCTAssertTrue(try XCTUnwrap(AutoBackupWords.question(missing, for: "Ada", isArriving: true)).contains("twice"))
        XCTAssertNil(AutoBackupWords.question(file(entries: 0), for: "Ada", isArriving: true))
        let twin = LostLog(id: UUID(), name: "Bea", birthDate: start, copy: AutoBackup.Copy(url: URL(fileURLWithPath: "/x"), date: start, entries: 3))
        XCTAssertFalse(LostLogWords.question(twin, besides: "Ada", canAdd: true).contains("twice"))
        XCTAssertTrue(LostLogWords.question(twin, besides: "Ada", canAdd: true, isArriving: true).contains("twice"))
    }
}
