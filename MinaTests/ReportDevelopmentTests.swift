import CoreData
import XCTest
@testable import Mina

/// What the pediatrician's page says about her development: the list for her
/// age, dated, and nothing that turns an empty box into a verdict.
final class ReportDevelopmentTests: XCTestCase {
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
        baby = try logbook.createBaby(name: "Test", birthDate: at(1, 7, month: 6), in: context)
    }

    private func at(_ day: Int, _ hour: Int = 12, month: Int = 9, year: Int = 2026) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
    }

    private func tick(_ label: String, _ date: Date) throws {
        var draft = EntryDraft(kind: .milestone, startedAt: date)
        draft.label = label
        try logbook.add(draft, to: baby, in: context, save: false)
    }

    private func tummyTime(_ minutes: Double, _ date: Date) throws {
        var draft = EntryDraft(kind: .tummyTime, startedAt: date)
        draft.endedAt = date.addingTimeInterval(minutes * 60)
        try logbook.add(draft, to: baby, in: context, save: false)
    }

    /// The same two weeks and eight rows Trends hands over.
    private func report(now: Date) throws -> ReportContent {
        let all = logbook.entries(for: baby, from: .distantPast, in: context)
        let entries = all.filter { ($0.startedAt ?? now) >= now.addingTimeInterval(-14 * 86_400) }
        let stats = TrendMath.stats(entries: entries, days: 14, now: now, calendar: calendar)
        return ReportContent(babyName: "Test", birthDate: baby.birthDate, age: "", stats: Array(stats.suffix(8)), entries: entries,
                             growth: [], milestones: all.filter { $0.kind == .milestone }, unit: .milliliters, calendar: calendar)
    }

    private func development(now: Date) throws -> ReportContent.Section? {
        try report(now: now).sections.first { $0.title.hasPrefix("Development") }
    }

    private func written(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }

    func testItListsWhatIsTickedWithDatesAndTheRestWithoutAVerdict() throws {
        try tick("By 4 months: looks at her hands with interest.", at(10, month: 8))
        try tick("By 4 months: chuckles when you try to make her laugh.", at(18, month: 10))
        let content = try report(now: at(20, month: 10))
        let section = try XCTUnwrap(content.sections.first { $0.title.hasPrefix("Development") })
        XCTAssertEqual(section.title, "Development: the CDC's list for 4 months")
        XCTAssertEqual(section.lines.count, 4)
        XCTAssertEqual(section.lines[0], "Counted from her birthday, she reached 4 months on \(written(try at(1, month: 10))).")
        XCTAssertEqual(section.lines[1], "Ticked \(written(try at(18, month: 10))): chuckles when you try to make her laugh")
        XCTAssertEqual(section.lines[2], "Ticked \(written(try at(10, month: 8))): looks at her hands with interest", "ticked before the charts' two weeks")
        let rest = section.lines[3]
        XCTAssertTrue(rest.hasPrefix("The rest aren't ticked in Mina, which may only mean nobody has noted them. To talk over: "), rest)
        XCTAssertTrue(rest.contains("swings her arm at toys; "))
        XCTAssertFalse(rest.contains("chuckles"))
        XCTAssertEqual(section.footnote, Development.aboutMilestones, "a conversation, not a test, and what to do if she came early")
        XCTAssertFalse(content.sections.contains { $0.title.hasPrefix("Notes") }, "the same tick is not listed twice")
    }

    func testNothingTickedSaysItCannotTell() throws {
        XCTAssertNil(try development(now: at(20, month: 10)), "an empty log has no page")
        try tummyTime(5, at(20, 9, month: 10))
        let section = try XCTUnwrap(try development(now: at(20, month: 10)))
        XCTAssertEqual(section.lines.count, 2, "today's tummy time isn't a day's worth yet")
        XCTAssertTrue(section.lines[1].hasPrefix("None of these is ticked in Mina, so this page can't say which she does. To talk over: "), section.lines[1])
    }

    func testEverythingTickedLeavesNothingOver() throws {
        let list = try XCTUnwrap(Development.checklists.first { $0.month == 4 })
        let items = list.milestones.flatMap(\.items)
        for item in items { try tick(list.label(item), at(18)) }
        // The other parent's phone ticked one too, and knew it was the day before.
        try tick(list.label(items[0]), at(17))
        let section = try XCTUnwrap(try development(now: at(20)))
        XCTAssertEqual(section.lines.count, 1 + items.count)
        XCTAssertEqual(section.lines.filter { $0.hasSuffix(items[0]) }, ["Ticked \(written(try at(17))): \(items[0])"])
    }

    func testOtherMilestonesStayWithTheNotes() throws {
        try tick("First night at Grandma's", at(18))
        try tick("By 2 months: looks at your face.", at(17))
        let notes = try XCTUnwrap(try report(now: at(20)).sections.first { $0.title.hasPrefix("Notes") })
        XCTAssertEqual(notes.lines.count, 2)
        XCTAssertTrue(notes.lines[0].hasSuffix("First night at Grandma's"))
    }

    func testTummyTimeCountsOnlyTheDaysItWasLogged() throws {
        try tummyTime(6, at(15, 9))
        try tummyTime(10, at(15, 15))
        try tummyTime(20, at(18))
        try tummyTime(3, at(20, 9))
        let line = try XCTUnwrap(try development(now: at(20))?.lines.last)
        XCTAssertEqual(line, "Tummy time: 18m a day, averaged over days with some logged (2 of the last 7).")
    }

    func testTummyTimeStopsWithItsAge() throws {
        try tummyTime(20, at(18, month: 12))
        let lines = try XCTUnwrap(try development(now: at(20, month: 12))?.lines)
        XCTAssertTrue(lines.last?.hasPrefix("Tummy time") == true, "the 6-month list")
        try tummyTime(20, at(18, month: 1, year: 2027))
        XCTAssertNil(try development(now: at(20, month: 1, year: 2027)), "seven months, with nothing ticked for nine")
        try tummyTime(20, at(8, month: 3, year: 2027))
        XCTAssertFalse(try XCTUnwrap(try development(now: at(10, month: 3, year: 2027))).lines.contains { $0.hasPrefix("Tummy time") }, "the 9-month list")
    }

    func testTheAgeItGoesBy() throws {
        try tick("First bath", at(18))
        let onTheDay = try XCTUnwrap(try development(now: at(1, month: 10)))
        XCTAssertTrue(onTheDay.lines[0].hasPrefix("Counted from her birthday, she reached 4 months on "), "born at 7 AM, she's 4 months all day")
        XCTAssertNotNil(try development(now: at(20, month: 6, year: 2029)), "through the month she turns 3")
        XCTAssertNil(try development(now: at(2, month: 7, year: 2029)), "past the last list")
        XCTAssertNil(try development(now: at(20, month: 5)), "not born yet")
        baby.birthDate = nil
        XCTAssertNil(try development(now: at(20)), "no birthday to count from")
    }
}
