import CoreData
import XCTest
@testable import Mina

/// The CSV is opened in Excel, Numbers or Sheets, often by a pediatrician.
final class CSVExportTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        baby = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
    }

    private func csv() throws -> String {
        try XCTUnwrap(String(data: Backup.csvData(baby: baby, in: context), encoding: .utf8))
    }

    func testNotesThatLookLikeFormulasStayText() throws {
        for note in ["- fussy all night", "+ 2 burps", "=HYPERLINK(\"https://example.com\")", "@ grandma's", "calm - slept"] {
            var draft = EntryDraft(kind: .note, startedAt: start)
            draft.note = note
            draft.loggedBy = "Mom"
            try logbook.add(draft, to: baby, in: context)
        }
        let text = try csv()
        XCTAssertTrue(text.contains(",'- fussy all night,"))
        XCTAssertTrue(text.contains(",'+ 2 burps,"))
        XCTAssertTrue(text.contains(",\"'=HYPERLINK(\"\"https://example.com\"\")\","))
        XCTAssertTrue(text.contains(",'@ grandma's,"))
        XCTAssertTrue(text.contains(",calm - slept,"))
    }

    /// Whether there is a picture is in the small one. A CSV of two years read
    /// every full one from the disk to say "true".
    func testAPictureIsMarkedWithoutReadingIt() throws {
        var draft = EntryDraft(kind: .note, startedAt: start)
        draft.photo = EntryPhoto(full: Data([1, 2, 3]), thumb: Data([4]))
        let entry = try logbook.add(draft, to: baby, in: context)
        entry.photo = nil
        try context.save()
        XCTAssertTrue(try csv().hasSuffix(",true\r\n"))
    }

    func testMilkTakenFromTheStashStaysANumber() throws {
        var draft = EntryDraft(kind: .stash, startedAt: start)
        draft.amountML = -60
        try logbook.add(draft, to: baby, in: context)
        XCTAssertTrue(try csv().contains(",-60,"))
    }

    func testSolidsReadAsFoodAndAllergens() throws {
        for (food, allergens) in [("Egg on toast", ["Wheat", "Egg"]), ("Pear", [])] {
            var draft = EntryDraft(kind: .solid, startedAt: start)
            draft.label = SolidMetadata.encode(food: food, allergens: allergens)
            try logbook.add(draft, to: baby, in: context)
        }
        let text = try csv()
        XCTAssertTrue(text.contains(",\"Egg on toast (allergens: Egg, Wheat)\","))
        XCTAssertTrue(text.contains(",Pear,"))
        XCTAssertFalse(text.contains("\u{1F}"))
    }
}
