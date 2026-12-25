import CoreData
import XCTest
@testable import Mina

/// A timer ran on for 17 hours. Today, History and Trends say so. The Sunday
/// notification and Siri had it in their numbers without a word.
final class LongSleepSpokenTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current
    /// Sunday the 20th, at noon. The digest at 7 PM is about the 13th to the 19th.
    private var now: Date { at(20, 12) }

    override func setUpWithError() throws {
        Prefs.defaults.removeObject(forKey: LongSleep.answeredKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: calendar.date(from: DateComponents(year: 2026, month: 1, day: 5))!, in: context)
    }
    override func tearDown() {
        Prefs.defaults.removeObject(forKey: LongSleep.answeredKey)
        (logbook, baby) = (nil, nil)
    }

    private func at(_ day: Int, _ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour))! }

    /// Ten hours from 8 PM, but for one night in `long`, which has 17.
    @discardableResult
    private func nights(_ days: ClosedRange<Int>, long: Int? = nil, for child: Baby? = nil) throws -> LogEntry? {
        var found: LogEntry?
        for day in days {
            for hour in [7, 12, 18] {
                var bottle = EntryDraft(kind: .bottle, startedAt: at(day, hour))
                bottle.amountML = 180
                try logbook.add(bottle, to: child ?? baby, in: context, save: false)
            }
            var sleep = EntryDraft(kind: .sleep, startedAt: at(day, 20))
            sleep.endedAt = sleep.startedAt.addingTimeInterval((day == long ? 17 : 10) * 3600)
            let entry = try logbook.add(sleep, to: child ?? baby, in: context, save: false)
            if day == long { found = entry }
        }
        return found
    }

    private func digest() -> String {
        let weeks = WeeklyDigest.weeks(until: at(20, 19), in: context, logbook: logbook, now: now, calendar: calendar, isShared: { _ in false })
        return WeeklyDigest.message(for: weeks, unit: .ounces)?.body ?? ""
    }

    // MARK: Sunday

    func testTheDigestSaysThatOneIsTooLong() throws {
        try nights(5...19, long: 16)
        XCTAssertTrue(digest().contains("one sleep of 17h, where a timer may have run on"), digest())
        XCTAssertFalse(digest().contains("longest stretch"), digest())
    }

    /// Seven hours more from one timer is no change in how she sleeps.
    func testNorIsItComparedWithTheWeekBefore() throws {
        try nights(5...19, long: 16)
        XCTAssertFalse(digest().contains("Versus last week"), digest())
    }

    func testNorIsTheWeekAfter() throws {
        try nights(5...19, long: 9)
        XCTAssertFalse(digest().contains("Versus last week"), digest())
    }

    func testAnOrdinaryWeekIsAsBefore() throws {
        try nights(5...19)
        XCTAssertTrue(digest().hasSuffix("longest stretch 10h."), digest())
    }

    /// "She did sleep that long", said her parents.
    func testNotOnceItIsAnswered() throws {
        let sleep = try XCTUnwrap(try nights(5...19, long: 16))
        let id = try XCTUnwrap(LongSleep.find(in: [sleep], birthDate: baby.birthDate, from: at(13, 0), now: now).first?.id)
        Prefs.defaults.set(id, forKey: LongSleep.answeredKey)
        XCTAssertTrue(digest().contains("longest stretch 17h"), digest())
    }

    func testWithTwinsItTakesThePlaceOfTheAverage() throws {
        let ada = try logbook.createBaby(name: "Ada", birthDate: calendar.date(from: DateComponents(year: 2026, month: 1, day: 5))!, in: context)
        try nights(5...19, long: 16)
        try nights(5...19, for: ada)
        let lines = digest().components(separatedBy: "\n")
        XCTAssertTrue(lines.contains { $0.hasPrefix("Mina: ") && $0.contains("one sleep of 17h to check") && !$0.contains("sleep a day") }, digest())
        XCTAssertTrue(lines.contains { $0.hasPrefix("Ada: ") && $0.contains("10h sleep a day") }, digest())
    }

    // MARK: Siri

    func testSiriSaysItAfterTheDay() throws {
        try nights(14...19, long: 16)
        let entries = logbook.entries(for: baby, from: at(13, 0), in: context)
        func said(_ day: Int) -> String { LongSleep.spoken(in: entries, birthDate: baby.birthDate, from: at(day, 0), to: at(day + 1, 0), now: now) }
        XCTAssertEqual(said(16), " One sleep of 17 hours is very long. If she woke sooner, that total is too much, and you can set when she woke in Mina.")
        XCTAssertEqual(said(17), said(16), "it ran into the next day's total")
        for day in [15, 18] { XCTAssertEqual(said(day), "", "day \(day)") }
    }

    func testTheDayShortcutsAskForHasIt() async throws {
        try nights(14...19, long: 16)
        try Logbook.commit(context)
        let id = baby.id, tooLong = try await DaySummaryEntity.load(day: at(16, 0), babyID: id, now: now, logbook: logbook).spoken
        XCTAssertTrue(tooLong.contains(" of sleep. One sleep of 17 hours is very long."), tooLong)
        let usual = try await DaySummaryEntity.load(day: at(15, 0), babyID: id, now: now, logbook: logbook).spoken
        XCTAssertTrue(usual.hasSuffix(" of sleep."), usual)
    }

    func testSiriSaysItAsSheWakes() throws {
        try logbook.add(EntryDraft(kind: .sleep, startedAt: at(19, 21)), to: baby, in: context)
        XCTAssertTrue(try EndSleepIntent.wake(baby, in: context, logbook: logbook, now: at(20, 12)).hasSuffix("She slept 15 hours. That is very long for one sleep. If she woke sooner, you can set when in Mina."))
        try logbook.add(EntryDraft(kind: .sleep, startedAt: at(20, 13)), to: baby, in: context)
        XCTAssertTrue(try EndSleepIntent.wake(baby, in: context, logbook: logbook, now: at(20, 15)).hasSuffix("She slept 2 hours."))
    }
}
