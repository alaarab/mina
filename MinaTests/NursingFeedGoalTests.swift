import CoreData
import XCTest
@testable import Mina

/// "Nurse at least 8 to 12 times every 24 hours": the AAP on a newborn who nurses.
/// In weeks 3 and 4 her goal was 7, and 7 of 7 said "done".
final class NursingFeedGoalTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current
    /// Three in the afternoon, on the day she is 20 days old.
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 24, hour: 15))!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: try XCTUnwrap(calendar.date(byAdding: .day, value: -20, to: calendar.startOfDay(for: now))), in: context)
    }
    override func tearDown() { (logbook, baby) = (nil, nil) }

    private func feed(_ kind: EntryKind, daysAgo: Int, hours: [Int]) throws {
        for hour in hours {
            let start = try XCTUnwrap(calendar.date(bySettingHour: hour, minute: 0, second: 0, of: try XCTUnwrap(calendar.date(byAdding: .day, value: -daysAgo, to: now))))
            var draft = EntryDraft(kind: kind, startedAt: start)
            draft.endedAt = start.addingTimeInterval(900)
            if kind == .bottle { draft.amountML = 90 }
            try logbook.add(draft, to: baby, in: context, save: false)
        }
    }
    private func feeds(_ day: Int, nurses: Bool) -> Double? { Goals.guideTargets(for: Guidance.stage(forAgeDays: day), ageDays: day, nurses: nurses, now: now)[.feeds] }

    // MARK: The number

    func testANursingNewbornHasEight() {
        for day in 0..<28 { XCTAssertEqual(feeds(day, nurses: true), 8, "day \(day)") }
    }

    func testABottleFedBabyStaysWhereSheIs() {
        for day in 14..<28 { XCTAssertEqual(feeds(day, nurses: false), 7, "day \(day)") }
    }

    /// The page is about newborns. From four weeks on nursing changes nothing.
    func testItEndsWithHerFourthWeek() {
        for day in [28, 55, 56, 90, 120, 400] { XCTAssertEqual(feeds(day, nurses: true), feeds(day, nurses: false), "day \(day)") }
    }

    /// How much milk she needs doesn't go by how many times she nurses.
    func testTheOtherGoalsStay() {
        let stage = Guidance.stage(forAgeDays: 20)
        for grams in [nil, 3900.0] {
            var nursing = Goals.guideTargets(for: stage, ageDays: 20, weightGrams: grams, nurses: true, now: now)
            nursing[.feeds] = 7
            XCTAssertEqual(nursing, Goals.guideTargets(for: stage, ageDays: 20, weightGrams: grams, now: now))
        }
    }

    func testWhatHerParentsSetComesFirst() {
        XCTAssertEqual(Goals.targets(for: Guidance.stage(forAgeDays: 20), ageDays: 20, nurses: true, custom: [.feeds: 6], now: now)[.feeds], 6)
    }

    func testSevenOfEightIsNotDone() throws {
        var summary = DaySummary()
        summary.feeds = 7
        summary.nursingCount = 7
        let night = try XCTUnwrap(calendar.date(bySettingHour: 22, minute: 0, second: 0, of: now))
        let goal = try XCTUnwrap(Goals.evaluate(summary: summary, lastFeed: now, stage: Guidance.stage(forAgeDays: 20), ageDays: 20, nurses: true, now: night).first { $0.kind == .feeds })
        XCTAssertEqual(goal.detail, "7 of 8 · short today")
    }

    // MARK: What is logged

    func testMostOfTheLastThreeDays() throws {
        XCTAssertFalse(logbook.mostlyNurses(baby, now: now, in: context), "nothing logged")
        try feed(.bottle, daysAgo: 3, hours: Array(0..<24))
        XCTAssertFalse(logbook.mostlyNurses(baby, now: now, in: context))
        try feed(.nursing, daysAgo: 2, hours: [1, 5])
        XCTAssertTrue(logbook.mostlyNurses(baby, now: now, in: context), "the bottles are from before")
        try feed(.bottle, daysAgo: 1, hours: [2, 6])
        XCTAssertFalse(logbook.mostlyNurses(baby, now: now, in: context), "half is not most")
        try feed(.nursing, daysAgo: 0, hours: [3])
        XCTAssertTrue(logbook.mostlyNurses(baby, now: now, in: context))
    }

    /// Ask is told what Today shows.
    func testAskHasTheSameGoal() throws {
        func ask() throws -> String { AskContext.build(babyName: "Mina", birthDate: baby.birthDate, entries: try AskContext.entries(for: baby, in: context, now: now), unit: .ounces, now: now) }
        try feed(.bottle, daysAgo: 1, hours: [0, 3, 6])
        XCTAssertTrue(try ask().contains("Targets for a whole day: 7 milk feeds, "))
        try feed(.nursing, daysAgo: 1, hours: [9, 12, 15, 18])
        XCTAssertTrue(try ask().contains("Targets for a whole day: 8 milk feeds, "))
    }

    /// Nor would a test notice that Today had left it out.
    func testTodayGoesByWhatIsLogged() throws {
        func goal() -> String? {
            let summary = DaySummary(entries: logbook.entries(for: baby, from: calendar.startOfDay(for: now), in: context), day: now, now: now)
            return TodayFacts(baby: baby, now: now, logbook: logbook, in: context).goals(for: summary, lastFeed: nil, custom: [:]).first { $0.kind == .feeds }?.detail
        }
        try feed(.bottle, daysAgo: 0, hours: [1, 4, 7, 10])
        XCTAssertEqual(goal(), "4 of 7 · on track")
        try feed(.nursing, daysAgo: 1, hours: [2, 5, 8, 11, 14])
        XCTAssertEqual(goal(), "4 of 8 · on track")
    }

    func testTheGuideSaysWhere() {
        XCTAssertTrue(Guidance.stage(forAgeDays: 20).feeding.contains { $0.contains("If she nurses, at least 8 times in 24 hours") })
    }
}
