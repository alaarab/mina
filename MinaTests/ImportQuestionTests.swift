import CoreData
import XCTest
@testable import Mina

/// A parent of twins on a new phone, with only one of them added so far.
final class ImportQuestionTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var olivia: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        olivia = try logbook.createBaby(name: "Olivia", birthDate: start, in: context)
        try logbook.add(EntryDraft(kind: .bottle, startedAt: start), to: olivia, in: context)
    }

    private func file(_ name: String, entries: Int = 2) -> Backup.File {
        Backup.File(babyName: name, birthDate: start, entries: (0..<entries).map {
            Backup.Entry(id: UUID(), kind: "bottle", startedAt: start.addingTimeInterval(Double($0) * 3600), amountML: 90, weightGrams: 0, lengthCM: 0, headCM: 0, temperatureC: 0)
        })
    }

    func testTheOtherTwinsFileIsAskedAbout() throws {
        let question = try XCTUnwrap(ImportQuestion(file("Emma"), into: olivia, in: context))
        XCTAssertEqual(question.title, "Import Emma's file into Olivia's log?")
        XCTAssertTrue(question.text.contains("a log for Emma, with 2 entries"), question.text)
        XCTAssertEqual(question.file.entries.count, 2)
    }

    func testNothingIsAskedAboutTheLogsOwnFile() throws {
        XCTAssertNil(try ImportQuestion(file("olivia"), into: olivia, in: context))
        // Exported before she was renamed: some of it is still in the log.
        let own = try Backup.makeFile(baby: olivia, in: context)
        olivia.name = "Olivia Rose"
        XCTAssertNil(try ImportQuestion(own, into: olivia, in: context))
        XCTAssertNil(try ImportQuestion(file("Emma", entries: 0), into: olivia, in: context), "nothing would go in")
    }

    /// Asking first would only put a tap before the refusal.
    func testAFileOfAnotherBabyHereIsRefusedAsBefore() throws {
        _ = try logbook.createBaby(name: "Emma", birthDate: start, in: context)
        XCTAssertNil(try ImportQuestion(file("Emma"), into: olivia, in: context))
        XCTAssertThrowsError(try Backup.add(file("Emma"), to: olivia, in: context))
    }
}
