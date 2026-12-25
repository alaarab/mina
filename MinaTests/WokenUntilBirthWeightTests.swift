import CoreData
import XCTest
@testable import Mina

/// Three weeks old, still under her birth weight, and sleeping five and a half hours
/// between feeds. Today said to wake her every 4 hours until she is back to it, and on
/// the same screen expected her next feed after five and a half. The alarm that follows
/// that guess rang then.
final class WokenUntilBirthWeightTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var baby: Baby!
    private let now = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    private var before: (isOn: Bool, gap: Int) = (false, 180)
    private var lastFeed: Date { now.addingTimeInterval(-1800) }

    override func setUpWithError() throws {
        before = (FeedAlarm.isOn, FeedAlarm.gapMinutes)
        (FeedAlarm.isOn, FeedAlarm.gapMinutes) = (true, 0)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: day(-21), in: context)
        for index in 0..<6 { try logbook.add(EntryDraft(kind: .bottle, startedAt: lastFeed.addingTimeInterval(-Double(index) * 5.5 * 3600)), to: baby, in: context) }
    }

    override func tearDown() {
        (FeedAlarm.isOn, FeedAlarm.gapMinutes) = before
    }

    private func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: now)! }

    private func weigh(_ grams: Double, on day: Date) throws {
        var draft = EntryDraft(kind: .growth, startedAt: day)
        draft.weightGrams = grams
        try logbook.add(draft, to: baby, in: context)
    }

    /// Today, the reminder, the alarm and what Ask is given.
    private func check(_ hours: Double, _ message: String, line: UInt = #line) throws {
        let due = lastFeed.addingTimeInterval(hours * 3600)
        XCTAssertEqual(TodayLog.nextFeed(for: baby, now: now, logbook: logbook, in: context)?.expectedAt, due, "Today: \(message)", line: line)
        let outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, for: baby, now: now))
        XCTAssertEqual(outlook.reminder?.expectedAt, due, "the reminder: \(message)", line: line)
        XCTAssertEqual(outlook.alarm.due, due, "the alarm: \(message)", line: line)
        let entries = try AskContext.entries(for: baby, in: context, now: now)
        let ask = AskContext.build(babyName: "Mina", birthDate: baby.birthDate, entries: entries, unit: .ounces, now: now, in: .unitedStates)
        let basis = try XCTUnwrap(outlook.reminder?.basis)
        XCTAssertTrue(ask.contains("going by \(basis)."), "Ask: \(message)", line: line)
    }

    func testTheNextFeedIsWithinFourHoursUntilSheIsBackToHerBirthWeight() throws {
        try check(5.5, "no weight says otherwise")
        try weigh(3500, on: day(-21))
        try weigh(3300, on: day(-2))
        let goals = TodayFacts(baby: baby, now: now, logbook: logbook, in: context).goals(for: DaySummary(), lastFeed: now.addingTimeInterval(-4 * 3600), custom: [:])
        XCTAssertTrue(try XCTUnwrap(Goals.concern(goals, ageDays: 21)).hasPrefix("Newborns should be woken to feed every 4 hours"))
        try check(4, "she isn't back to it")
        try weigh(3550, on: day(-1))
        try check(5.5, "she is back to it, and sets it herself")
    }

    /// Weighed at the visit, with the alarm for the next feed already set.
    func testAWeightSetsTheAlarmAgain() throws {
        let hook = Logbook.feedLogged
        defer { Logbook.feedLogged = hook }
        var alarms = 0
        Logbook.feedLogged = { _, _ in alarms += 1 }
        try weigh(3300, on: day(-2))
        XCTAssertEqual(alarms, 1)
        try logbook.add(EntryDraft(kind: .bath, startedAt: now), to: baby, in: context)
        XCTAssertEqual(alarms, 1, "a bath says nothing about her next feed")
    }
}
