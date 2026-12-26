import CoreData
import XCTest
@testable import Mina

/// The page for the first visits, with two parents logging: no list of what a
/// four-day-old doesn't do, and a weight both typed in comes once.
final class ReportFirstVisitTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private var persistence: PersistenceController!
    private var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return result
    }

    override func setUpWithError() throws {
        persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = persistence.container.viewContext
        baby = try logbook.createBaby(name: "Test", birthDate: at(16, 7), in: context)
    }

    private func at(_ day: Int, _ hour: Int = 12, month: Int = 9) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
    }

    private func log(_ kind: EntryKind, _ date: Date, configure: (inout EntryDraft) -> Void = { _ in }) throws {
        var draft = EntryDraft(kind: kind, startedAt: date)
        configure(&draft)
        try logbook.add(draft, to: baby, in: context, save: false)
    }

    private func sections(now: Date) throws -> [ReportContent.Section] {
        let all = logbook.entries(for: baby, from: .distantPast, in: context)
        let entries = all.filter { ($0.startedAt ?? now) >= now.addingTimeInterval(-14 * 86_400) }
        let stats = TrendMath.stats(entries: entries, days: 14, now: now, calendar: calendar)
        return ReportContent(babyName: "Test", birthDate: baby.birthDate, age: "", stats: Array(stats.suffix(8)), entries: entries,
                             growth: all.filter { $0.kind == .growth }, milestones: all.filter { $0.kind == .milestone }, unit: .milliliters, calendar: calendar).sections
    }

    private func development(now: Date) throws -> ReportContent.Section? { try sections(now: now).first { $0.title.hasPrefix("Development") } }
    private func growth(now: Date) throws -> [String] { try XCTUnwrap(try sections(now: now).first { $0.title == "Growth" }).lines }
    private func written(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }

    // MARK: Milestones

    func testAFourDayOldHasNoListOfWhatSheDoesNotDo() throws {
        try log(.bottle, at(19)) { $0.amountML = 45 }
        XCTAssertNil(try development(now: at(20)))
        try log(.tummyTime, at(19, 9)) { $0.endedAt = $0.startedAt.addingTimeInterval(240) }
        let section = try XCTUnwrap(try development(now: at(20)))
        XCTAssertEqual(section.title, "Development", "no list, so none is named")
        XCTAssertEqual(section.lines.count, 1)
        XCTAssertTrue(section.lines[0].hasPrefix("Tummy time: 4m a day"), section.lines[0])
        XCTAssertNil(section.footnote)
    }

    func testWhatWasTickedEarlyStays() throws {
        try log(.milestone, at(19)) { $0.label = "By 2 months: looks at your face." }
        let section = try XCTUnwrap(try development(now: at(20)))
        XCTAssertEqual(section.title, "Development: the CDC's list for 2 months")
        XCTAssertEqual(section.lines, [
            "Counted from her birthday, she reaches 2 months on \(written(try at(16, month: 11))). Until then, only what is ticked is listed.",
            "Ticked \(written(try at(19))): looks at your face",
        ])
        XCTAssertEqual(section.footnote, Development.aboutMilestones)
    }

    func testTheOpenOnesComeWithTheAgeTheListIsFor() throws {
        try log(.milestone, at(1, month: 11)) { $0.label = "By 2 months: looks at your face." }
        XCTAssertFalse(try XCTUnwrap(try development(now: at(15, month: 11))).lines.contains { $0.contains("To talk over") })
        let onTheDay = try XCTUnwrap(try development(now: at(16, 6, month: 11)))
        XCTAssertEqual(onTheDay.lines[0], "Counted from her birthday, she reached 2 months on \(written(try at(16, month: 11))).")
        XCTAssertTrue(onTheDay.lines.last?.contains("To talk over: ") == true, "\(onTheDay.lines)")
    }

    // MARK: One weight, two parents

    func testAWeightBothParentsTypedInComesOnce() throws {
        try log(.growth, at(19, 10)) { $0.weightGrams = 3100; $0.note = "At the clinic" }
        try log(.growth, at(19, 14)) { $0.weightGrams = 3100; $0.note = "Back in a week" }
        let lines = try growth(now: at(20))
        XCTAssertEqual(lines.count, 1, "\(lines)")
        XCTAssertTrue(lines[0].hasSuffix("At the clinic · Back in a week"), "both notes stay: \(lines[0])")
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 2, "the log keeps both")
    }

    func testAWeightTheOtherParentLoggedWithHerLengthComesOnce() throws {
        try log(.growth, at(19, 10)) { $0.weightGrams = 3100 }
        try log(.growth, at(19, 14)) { $0.weightGrams = 3100; $0.lengthCM = 50 }
        let lines = try growth(now: at(20))
        XCTAssertEqual(lines.count, 1, "\(lines)")
        XCTAssertTrue(lines[0].contains("Length"), "the fuller one stays: \(lines[0])")
    }

    func testTwoFullerOnesBothStayAndTheWeightGoesWithTheFirst() throws {
        try log(.growth, at(19, 9)) { $0.weightGrams = 3100; $0.note = "On our scale" }
        try log(.growth, at(19, 10)) { $0.weightGrams = 3100; $0.lengthCM = 50 }
        try log(.growth, at(19, 14)) { $0.weightGrams = 3100; $0.headCM = 35 }
        let lines = try growth(now: at(20))
        XCTAssertEqual(lines.count, 2, "\(lines)")
        XCTAssertEqual(lines.filter { $0.contains("On our scale") }, [lines[1]], "once, with the earlier one")
    }

    func testDistinctLengthsStaySeparateWhenRoundedToTheSameQuarterInch() throws {
        let before = Prefs.defaults.object(forKey: Prefs.bodyUnitKey)
        defer { Prefs.defaults.set(before, forKey: Prefs.bodyUnitKey) }
        let morning = try at(19, 10)
        try log(.growth, morning) { $0.lengthCM = 50; $0.note = "At home" }
        try log(.growth, morning.addingTimeInterval(60)) { $0.lengthCM = 50.4; $0.note = "At the clinic" }
        for unit in BodyUnit.allCases {
            Prefs.defaults.set(unit.rawValue, forKey: Prefs.bodyUnitKey)
            let lines = try growth(now: at(20))
            XCTAssertEqual(lines.count, 2, "\(unit): \(lines)")
            XCTAssertTrue(lines.first?.hasSuffix("At the clinic") == true)
            XCTAssertTrue(lines.last?.hasSuffix("At home") == true)
        }
    }

    func testAnotherValueOrAnotherDayIsAnotherLine() throws {
        try log(.growth, at(18)) { $0.weightGrams = 3100 }
        try log(.growth, at(19, 10)) { $0.weightGrams = 3100 }
        try log(.growth, at(19, 14)) { $0.weightGrams = 3200 }
        XCTAssertEqual(try growth(now: at(20)).count, 3)
    }
}
