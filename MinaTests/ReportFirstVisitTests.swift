import CoreData
import XCTest
@testable import Mina

/// The page for the first visits: no list of what a four-day-old doesn't do.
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
    private func written(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }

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
}
