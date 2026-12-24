import CoreData
import XCTest
@testable import Mina

/// What Today makes of its entries has to match what the widgets, the Watch
/// and the calendar say about the same log.
final class TodayLogTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Test", birthDate: start, in: context)
    }

    private func after(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    @discardableResult
    private func log(_ kind: EntryKind, from: Date, to: Date? = nil, label: String = "") throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: from)
        draft.endedAt = to
        draft.label = label
        return try logbook.add(draft, to: baby, in: context)
    }

    private var shown: [LogEntry] { logbook.entries(for: baby, from: .distantPast, in: context) }

    // MARK: Yesterday and today

    func testANightsSleepCountsOnBothDays() throws {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: start)
        func at(_ day: Int, _ hour: Int) -> Date {
            calendar.date(bySettingHour: hour, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: day, to: today)!)!
        }
        try log(.sleep, from: at(-3, 21), to: at(-2, 6))        // over before yesterday began
        try log(.bath, from: at(-2, 20))
        try log(.sleep, from: at(-2, 21), to: at(-1, 6))
        try log(.sleep, from: at(-1, 13), to: at(-1, 14))
        let night = try log(.sleep, from: at(-1, 21), to: at(0, 6))
        let bottle = try log(.bottle, from: at(0, 7))
        let now = at(0, 9)

        let fetched = try context.fetch(TodayLog.request(for: baby, now: now))
        XCTAssertEqual(fetched.count, 4)
        let days = TodayLog.days(fetched, now: now)
        XCTAssertEqual(days.map(\.day), [today, calendar.startOfDay(for: at(-1, 12))])
        XCTAssertEqual(days[0].entries, [bottle])
        XCTAssertEqual(days[0].summary.sleepSeconds, 6 * 3600)
        XCTAssertEqual(days[0].summary.feeds, 1)
        XCTAssertEqual(days[1].entries.first, night)
        XCTAssertEqual(days[1].entries.count, 2, "the night before belongs to the day before")
        XCTAssertEqual(days[1].summary.sleepSeconds, 10 * 3600)
    }

    /// Nobody ended the night before last; the morning nap shows when it was over.
    func testALeftoverFromTheEveningBeforeCountsUpToTheNextSleep() throws {
        let today = Calendar.current.startOfDay(for: start)
        func at(_ hours: Double) -> Date { today.addingTimeInterval(hours * 3600) }
        try log(.sleep, from: at(-27))
        try log(.sleep, from: at(-16), to: at(-15))
        let days = TodayLog.days(try context.fetch(TodayLog.request(for: baby, now: at(9))), now: at(9))
        XCTAssertEqual(days.map(\.entries.count), [1])
        XCTAssertEqual(days[0].summary.sleepSeconds, 9 * 3600)
    }

    // MARK: Running timers

    func testTodayAgreesWithTheWidgetsOnWhoIsAsleep() throws {
        XCTAssertNil(TodayLog.running(.sleep, in: shown, now: after(70)))
        let mom = try log(.sleep, from: start)
        XCTAssertEqual(TodayLog.running(.sleep, in: shown, now: after(70)), mom)

        // Dad's phone timed the same nap and has already ended it.
        let dad = try log(.sleep, from: after(5), to: after(60))
        XCTAssertNil(TodayLog.running(.sleep, in: shown, now: after(70)))
        XCTAssertNil(logbook.ongoingSleep(for: baby, in: context))
        dad.startedAt = start
        try context.save()
        XCTAssertNil(TodayLog.running(.sleep, in: shown, now: after(70)), "the same start on both phones")
        XCTAssertNil(logbook.ongoingSleep(for: baby, in: context))
    }

    func testASleepNobodyEndedIsNotShownForDays() throws {
        let sleep = try log(.sleep, from: start)
        XCTAssertEqual(TodayLog.running(.sleep, in: shown, now: after(23 * 60)), sleep)
        XCTAssertNil(TodayLog.running(.sleep, in: shown, now: after(25 * 60)))
    }

    func testNursingWithoutASideLogIsNotATimer() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        XCTAssertEqual(TodayLog.running(.nursing, in: shown, now: after(70)), entry)
        entry.label = nil       // "Mina nursed on the left", from a phone on 1.1.1
        try context.save()
        XCTAssertNil(TodayLog.running(.nursing, in: shown, now: after(70)))
        XCTAssertNil(logbook.ongoingNursing(for: baby, in: context))
    }

    func testOnlyTheLatestSleepCanStillBeGoing() throws {
        let nap = try log(.sleep, from: start, to: after(60))
        XCTAssertTrue(logbook.canStillBeAsleep(nap, now: after(90)), "ended by mistake")
        XCTAssertFalse(logbook.canStillBeAsleep(nap, now: after(25 * 60)))
        let next = try log(.sleep, from: after(120), to: after(150))
        XCTAssertFalse(logbook.canStillBeAsleep(nap, now: after(160)))
        XCTAssertTrue(logbook.canStillBeAsleep(next, now: after(160)))
        XCTAssertFalse(logbook.canStillBeAsleep(try log(.bath, from: after(155)), now: after(160)))
    }
}
