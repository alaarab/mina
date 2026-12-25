import CoreData
import XCTest
@testable import Mina

/// What the pediatrician reads: current, complete, and blank where nothing was logged.
final class ReportContentTests: XCTestCase {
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
        baby = try logbook.createBaby(name: "Test", birthDate: at(1, 0, month: 6), in: context)
    }

    private func at(_ day: Int, _ hour: Int = 0, month: Int = 9) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
    }

    @discardableResult
    private func log(_ kind: EntryKind, _ date: Date, configure: (inout EntryDraft) -> Void = { _ in }) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: date)
        configure(&draft)
        return try logbook.add(draft, to: baby, in: context, save: false)
    }

    private func report(name: String = "Test", now: Date) throws -> ReportContent {
        let entries = logbook.entries(for: baby, from: .distantPast, in: context)
        let stats = TrendMath.stats(entries: entries, days: 14, now: now, calendar: calendar)
        return ReportContent(babyName: name, birthDate: baby.birthDate, age: "3 months old", stats: Array(stats.suffix(8)), entries: entries.filter { ($0.startedAt ?? now) >= now.addingTimeInterval(-14 * 86_400) },
                             growth: entries.filter { $0.kind == .growth }, milestones: entries.filter { $0.kind == .milestone }, unit: .milliliters, calendar: calendar)
    }

    func testBlankIsNotZero() throws {
        try log(.bottle, at(17, 9)) { $0.amountML = 120 }
        try log(.bottle, at(18, 9)) { $0.amountML = 120 }
        // Nothing on the 19th.
        try log(.nursing, at(20, 9)) { $0.side = .left; $0.endedAt = $0.startedAt.addingTimeInterval(900) }
        let content = try report(now: at(21, 8))
        XCTAssertEqual(content.rows.count, 8)
        for row in content.rows + [try XCTUnwrap(content.average)] { XCTAssertEqual(row.count, ReportContent.columns.count) }
        XCTAssertEqual(Array(content.rows[4].dropFirst()), ["1", "–", "120 ml", "–", "–", "–", "–", "–"], "the 18th: no sleep logged, not <1m, and no diapers, not 0")
        XCTAssertEqual(Array(content.rows[5].dropFirst()), Array(repeating: "–", count: 8), "the 19th: nobody logged")
        XCTAssertEqual(content.rows.map { $0[0].hasSuffix("*") }, [true, true, true, true, false, true, false, true])
        XCTAssertEqual(content.average?[1], "1.0")
        XCTAssertEqual(content.average?[3], "60 ml", "a nursed day had no bottle, and counts")
        XCTAssertNotNil(content.footnote)
    }

    func testCorrectingAnAmountChangesTheReport() throws {
        let bottle = try log(.bottle, at(20, 9)) { $0.amountML = 90 }
        let before = try report(now: at(20, 12))
        XCTAssertEqual(before, try report(now: at(20, 13)), "an unchanged log needs no new file")
        bottle.amountML = 180
        XCTAssertNotEqual(before, try report(now: at(20, 12)))
    }

    func testGrowthGoesBackPastTheTable() throws {
        try log(.growth, at(1, 9, month: 6)) { $0.weightGrams = 3232 }
        try log(.growth, at(1, 9, month: 8)) { $0.weightGrams = 5128 }
        try log(.bottle, at(20, 9)) { $0.amountML = 90 }
        let growth = try XCTUnwrap(try report(now: at(20, 12)).sections.first)
        XCTAssertEqual(growth.title, "Growth")
        XCTAssertEqual(growth.lines.count, 2)
        XCTAssertTrue(growth.lines.allSatisfy { $0.contains("Weight 50th percentile") }, "\(growth.lines)")
    }

    func testListsSayWhatTheyLeaveOut() throws {
        for hour in 0..<23 { try log(.medicine, at(19, hour)) { $0.label = "Vitamin D" } }
        try log(.solid, at(20, 9)) { $0.label = SolidMetadata.encode(food: "Toast", allergens: ["Wheat", "Egg"]) }
        let sections = try report(now: at(20, 12)).sections
        let medicine = try XCTUnwrap(sections.first { $0.title.hasPrefix("Medicine") })
        XCTAssertEqual(medicine.lines.count, 21)
        XCTAssertEqual(medicine.lines.last, "and 3 earlier, in Mina")
        XCTAssertTrue(try XCTUnwrap(sections.first { $0.title.hasPrefix("Foods") }).lines[0].hasSuffix("Toast · Egg, Wheat"))
    }

    func testAnEmptyLogAndAnAwkwardName() throws {
        let content = try report(name: "Ann/Marie", now: at(20, 12))
        XCTAssertEqual(content.fileName, "Ann-Marie-week.pdf")
        XCTAssertNil(content.average)
        XCTAssertTrue(content.sections.isEmpty)
    }
}
