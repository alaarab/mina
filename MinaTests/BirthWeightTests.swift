import CoreData
import XCTest
@testable import Mina

/// Which weight in the log is taken for the one she was born with. Leo was born on March 3, 2026.
final class BirthWeightTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private var persistence: PersistenceController!

    override func setUpWithError() throws {
        persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = persistence.container.viewContext
        baby = try logbook.createBaby(name: "Leo", birthDate: at(0, 5), in: context)
    }

    /// `day` 0 is the birthday.
    private func at(_ day: Int, _ hour: Int = 12) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 3 + day, hour: hour))! }

    @discardableResult
    private func weigh(_ grams: Double, _ day: Int, _ hour: Int = 12) throws -> LogEntry {
        var draft = EntryDraft(kind: .growth, startedAt: at(day, hour))
        draft.weightGrams = grams
        return try logbook.add(draft, to: baby, in: context)
    }

    func testTheFirstFromHerBirthdayIsHerBirthWeight() throws {
        try weigh(3300, 1)
        try weigh(3480, 0, 20)
        try weigh(3500, 0, 6)
        let found = try XCTUnwrap(logbook.birthWeight(for: baby, in: context))
        XCTAssertEqual(found, BirthWeight(grams: 3500, at: at(0, 6), isFromHerBirthday: true))
        XCTAssertEqual(logbook.latestWeight(for: baby, in: context), LoggedWeight(grams: 3300, at: at(1), birth: found))
    }

    func testOneFromTheDayAfterCountsWhenThereIsNoneFromTheDay() throws {
        try weigh(3400, 1, 8)
        try weigh(3390, 1, 18)
        XCTAssertEqual(logbook.birthWeight(for: baby, in: context), BirthWeight(grams: 3400, at: at(1, 8), isFromHerBirthday: false))
    }

    /// By the third day she has lost some, and held against that she'd seem better off than she is.
    func testWithoutEitherThereIsNone() throws {
        try weigh(3300, 2)
        try weigh(3000, 16)
        XCTAssertNil(logbook.birthWeight(for: baby, in: context))
        XCTAssertNil(try XCTUnwrap(logbook.latestWeight(for: baby, in: context)).birth)
    }

    func testOneFromBeforeSheWasBornIsNotHers() throws {
        try weigh(3600, -1)
        XCTAssertNil(logbook.birthWeight(for: baby, in: context))
    }

    /// Open in the editor, she can't be held against what is being changed.
    func testAnEditedEntryIsNotItsOwnBirthWeight() throws {
        let first = try weigh(3500, 0, 6)
        XCTAssertNil(logbook.birthWeight(for: baby, apartFrom: first, in: context))
        try weigh(3480, 0, 20)
        XCTAssertEqual(logbook.birthWeight(for: baby, apartFrom: first, in: context)?.grams, 3480)
    }

    func testHalfAnOunceIsNoLoss() {
        let birth = BirthWeight(grams: 3500, at: at(0), isFromHerBirthday: true)
        XCTAssertFalse(birth.isMore(than: 3487), "3.5 kg told as 7 lb 11 oz")
        XCTAssertTrue(birth.isMore(than: 3485))
    }

    /// Weeks on, the weight she was born with is older than the entries Ask reads.
    func testAskFindsTheBirthWeightWeeksLater() throws {
        try weigh(3500, 0, 6)
        for day in 20...30 { try weigh(3400, day) }
        XCTAssertNotNil(BirthWeight.find(in: try AskContext.entries(for: baby, in: context, now: at(35)), birthDate: baby.birthDate))
    }
}
