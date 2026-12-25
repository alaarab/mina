import CoreData
import XCTest
@testable import Mina

/// The milk goal while she is under her birth weight, which is Mina's own decision. Leo was born on March 3, 2026 at 3,500 g.
final class MilkGoalAfterLossTests: XCTestCase {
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

    private var birth: BirthWeight { BirthWeight(grams: 3500, at: at(0, 6), isFromHerBirthday: true) }

    private func milk(_ grams: Double, birth: BirthWeight?, day: Int = 9) -> Double? {
        Goals.targets(for: Guidance.stage(forAgeDays: day), ageDays: day, weightGrams: grams, weighedAt: at(day), birth: birth, now: at(day))[.volume]
    }

    func testTheMilkGoalDoesNotFallBecauseSheLostWeight() throws {
        XCTAssertEqual(try XCTUnwrap(milk(3100, birth: nil)), 465, accuracy: 0.01, "as before, with nothing to go by")
        XCTAssertEqual(try XCTUnwrap(milk(3100, birth: birth)), 525, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(milk(3500, birth: birth)), 525, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(milk(4000, birth: birth)), 600, accuracy: 0.01, "back above it, her own weight counts again")
    }

    func testAskHasTheSameMilkGoal() throws {
        try weigh(3500, 0, 6)
        try weigh(3100, 9)
        let data = AskContext.build(babyName: "Leo", birthDate: baby.birthDate, entries: try AskContext.entries(for: baby, in: context, now: at(9, 13)), unit: .milliliters, now: at(9, 13), in: .unitedStates)
        XCTAssertTrue(data.contains("525 ml"), data)
    }
}
