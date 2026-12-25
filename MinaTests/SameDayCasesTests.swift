import CoreData
import XCTest
@testable import Mina

/// Where Mina said two things about the same day, one small case each. They were found by
/// `SameDayEverywhereTests`, which asks every place about hundreds of made-up logs.
final class SameDayCasesTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current
    /// Thursday the 24th, noon.
    private var now: Date { at(24, 12) }

    override func setUpWithError() throws {
        Prefs.defaults.removeObject(forKey: LongSleep.answeredKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        // Ten weeks old.
        baby = try logbook.createBaby(name: "Mina", birthDate: at(-46, 0), in: context)
    }

    override func tearDown() { (logbook, baby) = (nil, nil) }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))! }

    @discardableResult
    private func log(_ kind: EntryKind, _ start: Date, to end: Date? = nil, ml: Double = 0) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: start)
        (draft.endedAt, draft.amountML) = (end, ml)
        return try logbook.add(draft, to: baby, in: context, save: false)
    }

    private var entries: [LogEntry] { logbook.entries(for: baby, from: AskContext.start(now: now), in: context) }
    private func stat(_ day: Int) throws -> DayStat { try XCTUnwrap(TrendMath.stats(entries: entries, days: 14, now: now).first { $0.day == at(day, 0) }) }
    private func ask(_ start: String) -> String {
        AskContext.build(babyName: "Mina", birthDate: baby.birthDate, entries: entries, unit: .ounces, now: now).components(separatedBy: "\n").first { $0.hasPrefix(start) } ?? "nothing"
    }

    /// The other phone's clock is three minutes ahead. The feed was on Today, in the widgets and
    /// with Siri, and Ask said she last ate three hours ago.
    func testAskHasAFeedFromAFewMinutesAhead() throws {
        try log(.bottle, at(24, 9), ml: 100)
        try log(.bottle, at(24, 12, 3), ml: 100)
        XCTAssertEqual(DaySummary(entries: entries, day: now, now: now).feeds, 2)
        XCTAssertTrue(ask("Today so far").contains(": 2 milk feeds, "), ask("Today so far"))
        XCTAssertTrue(ask("Last milk feed").hasSuffix("(just now)."), ask("Last milk feed"))
    }

    /// She wakes four minutes from now, says the other phone. The total had her sleep up to
    /// now, and the longest stretch in it was longer.
    func testTheLongestSleepIsNotMoreThanSheHasHad() throws {
        try log(.sleep, at(24, 11, 2), to: at(24, 12, 4))
        XCTAssertEqual(try stat(24).summary.sleepSeconds, 58 * 60)
        XCTAssertEqual(try stat(24).longestSleep, 58 * 60)
    }

    /// Today had two hours in one stretch, and Trends, the report, Ask and the digest a longest
    /// stretch of an hour and ten minutes.
    func testANapTimedOnTwoPhonesIsOneStretch() throws {
        try log(.sleep, at(23, 13), to: at(23, 14))
        try log(.sleep, at(23, 13, 50), to: at(23, 15))
        XCTAssertEqual(try stat(23).summary.sleeps, 1)
        XCTAssertEqual(try stat(23).summary.sleepSeconds, 2 * 3600)
        XCTAssertEqual(try stat(23).longestSleep, 2 * 3600)
        XCTAssertEqual(WeeklyDigest.summary(entries: entries, from: at(17, 0), days: 7, now: now).longestSleep, 2 * 3600)
        XCTAssertTrue(ask("Longest single sleep").contains(": 2h, "), ask("Longest single sleep"))
        // Two naps with a minute between them are two.
        try log(.sleep, at(23, 15, 1), to: at(23, 18))
        XCTAssertEqual(try stat(23).longestSleep, 2 * 3600 + 59 * 60)
    }

    /// Her night is one stretch, on the evening it began, though one phone has the end of it.
    func testSoIsANight() throws {
        try log(.sleep, at(22, 22), to: at(23, 2))
        try log(.sleep, at(23, 0, 10), to: at(23, 6))
        XCTAssertEqual(try stat(22).longestSleep, 8 * 3600)
        XCTAssertEqual(try stat(23).longestSleep, 0)
        XCTAssertEqual(try stat(23).summary.sleepSeconds, 6 * 3600)
    }

    /// Ask says of the longest that it is too long to be one, also with a bit from the other phone before it.
    func testAskStillSaysWhenItIsTooLong() throws {
        try log(.sleep, at(22, 19, 50), to: at(22, 21))
        try log(.sleep, at(22, 20), to: at(23, 13))
        XCTAssertTrue(ask("Longest single sleep").contains(": 17h 10m, ") && ask("Longest single sleep").contains("Very long for one sleep"), ask("Longest single sleep"))
    }

    /// Up to 1.1.1 "Woke up" the next evening made it one sleep of 28 hours. The rest of it, on
    /// the third day, was in Today's total and in no other.
    func testASleepOfMoreThanADayIsTheSameEverywhere() throws {
        try log(.sleep, at(22, 21), to: at(24, 1))
        try log(.bottle, at(23, 12), ml: 100)
        try log(.sleep, at(24, 9), to: at(24, 10))
        let shown = try context.fetch(TodayLog.request(for: baby, now: now))
        XCTAssertEqual(DaySummary(entries: shown, day: now, now: now).sleepSeconds, 3600)
        XCTAssertEqual(try stat(24).summary.sleepSeconds, 3600)
        XCTAssertEqual(DaySummary(entries: logbook.entries(for: baby, from: at(23, 0), in: context), day: now, now: now).sleepSeconds, 3600, "the widgets and Siri")
        XCTAssertEqual(TodayLog.days(shown, now: now).map { $0.summary.sleepSeconds / 3600 }, [1, 24])
    }

    private func milk(_ ml: Double, goal: Double, unit: VolumeUnit = .ounces) throws -> Goal {
        var summary = DaySummary()
        (summary.feeds, summary.bottleML) = (6, ml)
        return try XCTUnwrap(Goals.evaluate(summary: summary, lastFeed: now, stage: nil, ageDays: 70, custom: [.volume: goal], unit: unit, now: at(24, 22)).first)
    }

    /// "24 oz of 24 oz · short today", and Siri said 24 of 24 ounces. She was three quarters of an ounce short.
    func testMilkShortOfItsGoalIsNotTheWholeGoal() throws {
        let ounce = VolumeUnit.millilitersPerOunce
        XCTAssertEqual(try milk(23.5 * ounce, goal: 24.25 * ounce).detail, "23.5 oz of 24.25 oz · short today")
        XCTAssertEqual(try milk(24.25 * ounce, goal: 24.25 * ounce).detail, "24 oz of 24 oz · done")
        XCTAssertEqual(try milk(22 * ounce, goal: 24.25 * ounce).detail, "22 oz of 24 oz · short today")
        XCTAssertEqual(try milk(23.7 * ounce, goal: 23.8 * ounce).detail, "23.7 oz of 23.8 oz · short today")
        XCTAssertEqual(try milk(599.6, goal: 600, unit: .milliliters).detail, "599.5 ml of 600 ml · short today")
        XCTAssertEqual(Goals.milk(23.5 * ounce, of: 24.25 * ounce, unit: .ounces).had, "23.5", "for the widgets and Siri")
    }

    /// Added up, six bottles of 4.5 oz are less than 27 oz by a hair, and that goal was never reached.
    func testSixBottlesOfFourAndAHalfAreTwentySeven() throws {
        let ounce = VolumeUnit.millilitersPerOunce, all = (0..<6).reduce(0) { sum, _ in sum + 4.5 * ounce }
        XCTAssertLessThan(all, 27 * ounce, "or this says nothing")
        XCTAssertEqual(try milk(all, goal: 27 * ounce).detail, "27 oz of 27 oz · done")
    }

    /// A widget is drawn ahead for after midnight, and the third day back is out of the count by then.
    /// The widgets can't be asked from here; this is how they ask.
    func testWhetherSheMostlyNursesIsAskedForEachDay() throws {
        for hour in [1, 4, 7, 10] { try log(.nursing, at(22, hour)) }
        for hour in [2, 6, 10] { try log(.bottle, at(23, hour), ml: 80) }
        let evening = at(24, 23), read = logbook.entries(for: baby, from: at(22, 0), in: context)
        for date in [evening, evening.addingTimeInterval(2 * 3600)] {
            XCTAssertEqual(Logbook.mostlyNurses(read, now: date), logbook.mostlyNurses(baby, now: date, in: context), "\(date)")
        }
        XCTAssertNotEqual(Logbook.mostlyNurses(read, now: evening), Logbook.mostlyNurses(read, now: evening.addingTimeInterval(2 * 3600)))
    }

    /// Today: "0 oz by bottle + 8 nursings", and on track. Siri said she had 0 of 24 ounces.
    func testNursingIsNotShortOfMilkWithSiri() throws {
        for hour in 1...8 { try log(.nursing, at(24, hour)) }
        func goals() -> [Goal] {
            Goals.evaluate(summary: DaySummary(entries: entries, day: now, now: now), lastFeed: at(24, 8), stage: baby.guideStage(on: now), ageDays: baby.ageDays(on: now), unit: Prefs.unit, now: now)
        }
        XCTAssertEqual(goals().first { $0.kind == .volume }?.nursedToo, true)
        XCTAssertFalse(Goals.spoken(goals()).contains(Prefs.unit == .ounces ? "ounces" : "milliliters"), Goals.spoken(goals()))
        XCTAssertTrue(Goals.spoken(goals()).hasPrefix("8 of "), Goals.spoken(goals()))
        try context.fetch(LogEntry.request()).forEach(context.delete)
        try log(.bottle, at(24, 8), ml: 100)
        XCTAssertTrue(Goals.spoken(goals()).contains(Prefs.unit == .ounces ? " ounces" : " milliliters"), Goals.spoken(goals()))
    }

    /// A family that writes down no diapers had "0 wet · 0 dirty" in Calendar, on the same day
    /// that has "no diapers logged" in Trends and Ask, and a dash in the report.
    func testCalendarSaysWhatNobodyLogged() throws {
        XCTAssertEqual("\(MonthGrid.words(DaySummary(), unit: .ounces))", #"(feeds: "no feeds logged", diapers: "no diapers logged", sleep: "no sleep logged")"#)
        var summary = DaySummary()
        (summary.feeds, summary.diapers, summary.wet, summary.sleepSeconds) = (3, 1, 1, 5400)
        XCTAssertEqual("\(MonthGrid.words(summary, unit: .ounces))", #"(feeds: "3 feeds", diapers: "1 wet · 0 dirty", sleep: "1h 30m")"#)
        summary.bottleML = 4 * VolumeUnit.millilitersPerOunce
        XCTAssertEqual(MonthGrid.words(summary, unit: .ounces).feeds, "3 feeds · 4 oz")
    }
}
