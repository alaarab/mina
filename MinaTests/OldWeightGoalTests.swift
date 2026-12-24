import CoreData
import XCTest
@testable import Mina

/// A birth weight, never followed by another, asked for 510 ml a day at four
/// months, where a baby nobody weighed is asked for 750.
final class OldWeightGoalTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var baby: Baby!
    private var saved: [Goal.Kind: Double] = [:]
    private let calendar = Calendar.current
    private var now: Date { at(0, 15) }

    override func setUpWithError() throws {
        saved = Goals.custom()
        Goals.setCustom([:])
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: at(-300, 0), in: context)
    }
    override func tearDown() { Goals.setCustom(saved); baby = nil; logbook = nil }

    private func at(_ day: Int, _ hour: Int) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: day, to: Date(timeIntervalSince1970: 1_780_000_000))!)!
    }

    private func weigh(_ grams: Double, daysAgo: Int, hour: Int = 10) throws {
        var draft = EntryDraft(kind: .growth, startedAt: at(-daysAgo, hour))
        draft.weightGrams = grams
        try logbook.add(draft, to: baby, in: context, save: false)
    }

    private func milk(_ ageDays: Int) throws -> Double {
        let weight = logbook.latestWeight(for: baby, in: context)
        let goals = Goals.evaluate(summary: DaySummary(), lastFeed: nil, stage: Guidance.stage(forAgeDays: ageDays), ageDays: ageDays,
                                   weightGrams: weight?.grams, weighedAt: weight?.at, unit: .milliliters, now: now)
        return try XCTUnwrap(goals.first { $0.kind == .volume }).target
    }

    /// 21, 35 and 120 days after she was born and last weighed.
    func testOnlyABirthWeight() throws {
        try weigh(3400, daysAgo: 21)
        XCTAssertEqual(try milk(21), 510, accuracy: 0.001, "three weeks: as before")
        try weigh(3400, daysAgo: 35)
        context.delete(try XCTUnwrap(logbook.entries(for: baby, from: at(-22, 0), in: context).first))
        XCTAssertEqual(try milk(35), 6 * 120, accuracy: 0.001, "five weeks: as for a baby nobody weighed")
        context.delete(try XCTUnwrap(logbook.entries(for: baby, from: at(-36, 0), in: context).first))
        try weigh(3400, daysAgo: 120)
        XCTAssertEqual(try milk(120), 5 * 150, accuracy: 0.001, "four months")
    }

    func testItHoldsForTwentyEightDays() throws {
        try weigh(4000, daysAgo: 28, hour: 1)
        XCTAssertEqual(try milk(60), 600, accuracy: 0.001)
        let weight = try XCTUnwrap(logbook.latestWeight(for: baby, in: context))
        let stage = Guidance.stage(forAgeDays: 40)
        let tomorrow = Goals.targets(for: stage, ageDays: 40, weightGrams: weight.grams, weighedAt: weight.at, now: at(1, 0))
        XCTAssertEqual(try XCTUnwrap(tomorrow[.volume]), 720, accuracy: 0.001)
    }

    /// An old weight is at least what she weighs now, so it is never talked down.
    func testAnOldWeightThatAsksForMoreStays() throws {
        try weigh(5200, daysAgo: 29)
        XCTAssertEqual(try milk(80), 780, accuracy: 0.001, "the guide has 600")
        try weigh(7500, daysAgo: 29, hour: 12)
        XCTAssertEqual(try milk(150), Goals.mostMLPerDay, accuracy: 0.001, "still never past 32 oz")
    }

    func testANewWeightTakesOver() throws {
        try weigh(3400, daysAgo: 60)
        try weigh(4300, daysAgo: 1)
        XCTAssertEqual(try milk(60), 645, accuracy: 0.001)
    }

    func testHerFirstWeekGoesByTheGuide() throws {
        try weigh(3400, daysAgo: 0)
        XCTAssertEqual(try milk(3), 8 * 30, accuracy: 0.001)
    }

    /// Ask reads the weight off its entries, the others from the log.
    func testAskQuotesTheSameGoal() throws {
        baby.birthDate = at(-120, 0)
        try weigh(3400, daysAgo: 120)
        let line = AskContext.build(babyName: "Mina", birthDate: baby.birthDate, entries: logbook.entries(for: baby, from: .distantPast, in: context), unit: .milliliters, now: now)
            .components(separatedBy: "\n").first { $0.hasPrefix("Targets for a whole day") }
        XCTAssertTrue(try XCTUnwrap(line).contains("\(Int(try milk(120))) ml of milk"), line ?? "")
        XCTAssertEqual(try milk(120), 750, accuracy: 0.001)
    }
}
