import CoreData
import XCTest
@testable import Mina

/// Nobody logged for a few days, and one evening somebody picks it up again.
/// That day has a feed or two in it, and the averages took it for a whole one.
final class PickedUpAgainTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!; return c }()

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: try at(1), in: context)
    }

    private func at(_ day: Int, _ hour: Int = 0) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour)))
    }

    private func bottles(_ day: Int, from hour: Int = 1) throws {
        for hour in stride(from: hour, to: 24, by: 3) {
            var draft = EntryDraft(kind: .bottle, startedAt: try at(day, hour))
            draft.amountML = 90
            try logbook.add(draft, to: baby, in: context, save: false)
        }
    }

    private func stats(now: Date) throws -> [DayStat] {
        let from = try XCTUnwrap(calendar.date(byAdding: .day, value: -15, to: calendar.startOfDay(for: now)))
        return TrendMath.stats(entries: logbook.entries(for: baby, from: from, in: context), days: 14, now: now, calendar: calendar)
    }

    func testThatEveningIsNotADayToAverage() throws {
        for day in 13...15 { try bottles(day) }
        try bottles(18, from: 20)
        try bottles(19)
        let now = try at(20, 9), stats = try stats(now: now)
        XCTAssertEqual(stats.filter(\.isFull).map(\.day), [try at(14), try at(15), try at(19)])
        XCTAssertEqual(DayAverages(Array(stats.dropLast().suffix(7))).feeds, 8, "not 6.5")

        let report = ReportContent(babyName: "Mina", birthDate: nil, age: "", stats: Array(stats.suffix(8)), entries: [], growth: [], milestones: [], unit: .milliliters, calendar: calendar)
        XCTAssertEqual(report.average?[1], "8.0")
        XCTAssertEqual(report.rows.filter { $0[0].hasSuffix("*") && $0[1] == "2" }.count, 1, "\(report.rows)")
        XCTAssertEqual(report.rows.filter { !$0[0].hasSuffix("*") }.map { $0[1] }, ["8", "8", "8"])
    }

    /// However long the gap was.
    func testTheDigestSaysTheSameAsTrends() throws {
        for gap in [1, 3, 12, 13, 14] {
            try setUpWithError()
            // Sunday the 20th, and back on Friday evening.
            try bottles(18 - gap - 1)
            try bottles(18, from: 20)
            try bottles(19)
            let now = try at(20, 18)
            let trends = DayAverages(Array(try stats(now: now).dropLast().suffix(7)))
            let week = try XCTUnwrap(WeeklyDigest.weeks(until: now, in: context, logbook: logbook, now: now, calendar: calendar).first).this
            XCTAssertEqual(week.nights, trends.days, "a gap of \(gap)")
            XCTAssertEqual(week.bottleMLPerDay, 720, "a gap of \(gap)")
            XCTAssertEqual(trends.bottleML, 720, "a gap of \(gap)")
        }
    }

    /// Back in the morning after a week or two, that day has most of a day in it. Trends
    /// looked back a day less than the others and left it out where they counted it.
    func testTheFirstMorningBackCountsOnEveryScreenOrNone() throws {
        for gap in 6...16 {
            try setUpWithError()
            try bottles(16 - gap - 1)
            try bottles(16, from: 9)
            for day in 17...19 { try bottles(day) }
            let now = try at(20, 18)
            let trends = DayAverages(Array(try stats(now: now).dropLast().suffix(7)))
            let week = try XCTUnwrap(WeeklyDigest.weeks(until: now, in: context, logbook: logbook, now: now, calendar: calendar).first).this
            XCTAssertEqual(week.nights, trends.days, "a gap of \(gap)")
            XCTAssertEqual(week.bottleMLPerDay, trends.bottleML, accuracy: 0.001, "a gap of \(gap)")
        }
    }

    /// From the morning on, most of a day is there.
    func testADayPickedUpInTheMorningStillCounts() throws {
        try bottles(15)
        try bottles(17, from: 9)
        XCTAssertEqual(try stats(now: try at(18, 9)).filter(\.isFull).map(\.day), [try at(17)])
    }
}
