import CoreData
import XCTest
@testable import Mina

/// What the made-up logs of `MadeUpLogTests` turned up, one small case each.
final class SameNumbersTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var baby: Baby!
    private let calendar = Calendar.current
    private var today: Date { calendar.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000)) }

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        // Nine months old: past the guide's feeds a day, so a guess is hers or none.
        baby = try logbook.createBaby(name: "Mina", birthDate: at(-280, 0), in: context)
    }

    private func at(_ day: Int, _ hour: Int) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: day, to: today)!)!
    }

    private func log(_ kind: EntryKind, _ start: Date, to end: Date? = nil) throws {
        var draft = EntryDraft(kind: kind, startedAt: start)
        draft.endedAt = end
        if kind == .bottle { draft.amountML = 200 }
        try logbook.add(draft, to: baby, in: context)
    }

    private func shownOnToday(now: Date) throws -> [LogEntry] { try context.fetch(TodayLog.request(for: baby, now: now)) }

    /// Three bottles a day: two days hold too few to tell her rhythm by, and
    /// Today said nothing while the reminder was set for noon.
    func testTodayAndAskGuessTheFeedTheReminderIsSetFor() throws {
        for day in -4...0 { for hour in [7, 12, 17] where day < 0 || hour == 7 { try log(.bottle, at(day, hour)) } }
        let now = at(0, 9)
        let reminder = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, for: baby, now: now)?.reminder)
        XCTAssertEqual(reminder.expectedAt, at(0, 12))
        XCTAssertEqual(TodayLog.nextFeed(for: baby, now: now, logbook: logbook, in: context), reminder)
        let ask = AskContext.build(babyName: "Mina", birthDate: baby.birthDate, entries: logbook.entries(for: baby, from: AskContext.start(now: now), in: context), unit: .ounces, now: now)
        XCTAssertTrue(ask.contains("going by \(reminder.basis)."), ask)
    }

    /// Mom's timer from eight in the evening was never stopped. Dad's nap at nine
    /// says when it was over, though that one ended before yesterday began.
    func testATimerLeftOpenTwoNightsAgoStopsWhereCalendarStopsIt() throws {
        try log(.sleep, at(-2, 20))
        try log(.sleep, at(-2, 21), to: at(-2, 22))
        try log(.sleep, at(-1, 9), to: at(-1, 10))
        let now = at(0, 8)
        let yesterday = try XCTUnwrap(TodayLog.days(try shownOnToday(now: now), now: now).last)
        XCTAssertEqual(yesterday.day, at(-1, 0))
        XCTAssertEqual(yesterday.summary.sleepSeconds, 3600, "not ten hours")
        XCTAssertEqual(yesterday.entries.count, 1)
    }

    /// Nothing was logged yesterday, but she had fallen asleep the evening
    /// before it, and Today fetches that sleep. It took it to mean the log
    /// covered all of today, and at ten at night no wet diaper was a warning.
    func testASkippedDayIsNoWorryAboutHerDiapers() throws {
        try log(.sleep, at(-2, 21), to: at(-1, 6))
        try log(.bottle, at(0, 20))
        let now = at(0, 22)
        let summary = DaySummary(entries: try shownOnToday(now: now), day: now, now: now)
        XCTAssertEqual(summary.coveredFrom, at(0, 20))
        let goals = Goals.evaluate(summary: summary, lastFeed: at(0, 20), stage: Guidance.stage(forAgeDays: 10), ageDays: 10, now: now)
        XCTAssertNil(Goals.concern(goals, ageDays: 10))
        // Without that sleep it was already so, as for the widgets and Siri, which don't fetch it.
        XCTAssertEqual(DaySummary(entries: logbook.entries(for: baby, from: at(-1, 0), in: context), day: now, now: now).coveredFrom, at(0, 20))
    }
}
