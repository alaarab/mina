import CoreData
import XCTest
@testable import Mina

/// Averages are quoted to a pediatrician, so a day only counts once it's whole.
final class DailyAverageTests: XCTestCase {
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
        baby = try logbook.createBaby(name: "Test", birthDate: Date(timeIntervalSince1970: 1_750_000_000), in: context)
    }

    private func at(_ day: Int, _ hour: Int = 0) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour)))
    }

    private func log(_ kind: EntryKind, _ day: Int, _ hour: Int, hours: Double = 0, configure: (inout EntryDraft) -> Void = { _ in }) throws {
        var draft = EntryDraft(kind: kind, startedAt: try at(day, hour))
        if hours > 0 { draft.endedAt = draft.startedAt.addingTimeInterval(hours * 3600) }
        configure(&draft)
        try logbook.add(draft, to: baby, in: context, save: false)
    }

    /// Eight 90 ml bottles and four diapers, one of them both wet and dirty.
    private func fullDay(_ day: Int, sleep: Double = 0) throws {
        for index in 0..<8 { try log(.bottle, day, index * 3) { $0.amountML = 90 } }
        for index in 0..<4 { try log(.diaper, day, 1 + index * 5) { $0.diaper = index == 0 ? .both : .wet } }
        if sleep > 0 { try log(.sleep, day, 1, hours: sleep) }
    }

    private var entries: [LogEntry] { logbook.entries(for: baby, from: .distantPast, in: context) }

    func testInstallEveningAndTodaySoFarStayOutOfTheAverage() throws {
        try log(.bottle, 17, 20) { $0.amountML = 90 }
        try fullDay(18); try fullDay(19)
        try log(.bottle, 20, 6) { $0.amountML = 90 }
        let stats = TrendMath.stats(entries: entries, days: 14, now: try at(20, 9), calendar: calendar)
        XCTAssertEqual(stats.count, 14)
        XCTAssertEqual(stats.last?.day, try at(20))
        XCTAssertEqual(stats.filter(\.isFull).map(\.day), [try at(18), try at(19)])
        let average = DayAverages(stats)
        XCTAssertEqual(average.days, 2)
        XCTAssertEqual(average.feeds, 8)
        XCTAssertEqual(average.bottleML, 720)
        XCTAssertEqual(average.diapers, 4, "a wet and dirty diaper is one change")
        XCTAssertEqual(average.wet, 4)
        XCTAssertEqual(average.dirty, 1)
    }

    func testADayNobodyLoggedAndAnUntimedDayOfSleep() throws {
        try fullDay(14, sleep: 14)
        try fullDay(15, sleep: 14)
        // The 16th has nothing, only the sleep that ran past midnight.
        try log(.sleep, 15, 22, hours: 8)
        try fullDay(17)
        let average = DayAverages(TrendMath.stats(entries: entries, days: 6, now: try at(18, 9), calendar: calendar))
        XCTAssertEqual(average.days, 2, "the 15th and 17th")
        XCTAssertEqual(average.feeds, 8)
        XCTAssertEqual(average.sleepSeconds, 16 * 3600, "the 17th has no sleep logged, which is not zero sleep")
    }

    func testNothingLoggedAveragesNothing() throws {
        let average = DayAverages(TrendMath.stats(entries: [], days: 14, now: try at(20), calendar: calendar))
        XCTAssertEqual(average.days, 0)
        XCTAssertEqual(average.feeds, 0)
        XCTAssertEqual(average.sleepSeconds, 0)
    }

    func testDigestForAWeekThatStartedOnThursday() throws {
        try log(.bottle, 17, 20) { $0.amountML = 90 }
        try fullDay(18); try fullDay(19)
        let sunday = try at(20, 19)
        let this = WeeklyDigest.summary(entries: entries, from: try at(13), days: 7, now: sunday, calendar: calendar)
        let last = WeeklyDigest.summary(entries: entries, from: try at(6), days: 7, now: sunday, calendar: calendar)
        XCTAssertEqual(WeeklyDigest.text(this: this, last: last, unit: .milliliters, babyName: "Mina"),
                       "Mina this week: 17 feeds, 720 ml a day by bottle, 8 wet and 2 dirty diapers. Daily numbers are from 2 full days of logging.")
    }

    func testDigestSaysWhenTheLongestStretchGrew() throws {
        for day in 5...12 { try fullDay(day, sleep: 5) }
        for day in 13...19 { try fullDay(day, sleep: 8) }
        let sunday = try at(20, 19)
        let this = WeeklyDigest.summary(entries: entries, from: try at(13), days: 7, now: sunday, calendar: calendar)
        let last = WeeklyDigest.summary(entries: entries, from: try at(6), days: 7, now: sunday, calendar: calendar)
        XCTAssertEqual(last.longestSleep, 5 * 3600, "this week's sleep is not last week's")
        XCTAssertEqual(WeeklyDigest.text(this: this, last: last, unit: .milliliters, babyName: "Mina"),
                       "Mina this week: 56 feeds, 720 ml a day by bottle, 28 wet and 7 dirty diapers, 8h of sleep a day, longest stretch 8h. Versus last week: up 3h of sleep a day, longest stretch up 3h.")
    }

    func testDigestDoesNotCompareWithAWeekThatBarelyExists() throws {
        try log(.bottle, 10, 20) { $0.amountML = 30 }
        try log(.bottle, 11, 8) { $0.amountML = 30 }
        for day in 13...19 { try fullDay(day) }
        let sunday = try at(20, 19)
        let this = WeeklyDigest.summary(entries: entries, from: try at(13), days: 7, now: sunday, calendar: calendar)
        let last = WeeklyDigest.summary(entries: entries, from: try at(6), days: 7, now: sunday, calendar: calendar)
        XCTAssertEqual(last.nights, 1)
        XCTAssertFalse(WeeklyDigest.text(this: this, last: last, unit: .ounces, babyName: "Mina").contains("Versus"))
    }
}
