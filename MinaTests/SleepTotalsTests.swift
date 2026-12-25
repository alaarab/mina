import CoreData
import XCTest
@testable import Mina

/// A day's sleep is hours she was asleep, however many entries say so.
final class SleepTotalsTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private var persistence: PersistenceController!

    override func setUpWithError() throws {
        persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = persistence.container.viewContext
        baby = try logbook.createBaby(name: "Test", birthDate: Date(timeIntervalSince1970: 1_750_000_000), in: context)
    }

    private func zoned(_ zone: String) -> Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(identifier: zone)!
        return result
    }

    private func addSleep(from start: Date, to end: Date?) throws -> LogEntry {
        var draft = EntryDraft(kind: .sleep, startedAt: start)
        draft.endedAt = end
        return try logbook.add(draft, to: baby, in: context)
    }

    func testTwoPhonesTimingOneNapCountItOnce() throws {
        let calendar = zoned("America/Los_Angeles")
        let day = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 1)))
        func at(_ hour: Double) -> Date { day.addingTimeInterval(hour * 3600) }
        let mom = try addSleep(from: at(1), to: at(5)), dad = try addSleep(from: at(1.5), to: at(5.5))
        let inside = try addSleep(from: at(2), to: at(3)), later = try addSleep(from: at(8), to: at(9))
        let summary = DaySummary(entries: [later, inside, dad, mom], day: day, now: at(12), calendar: calendar)
        XCTAssertEqual(summary.sleepSeconds, 5.5 * 3600, accuracy: 0.001)
        XCTAssertEqual(summary.sleeps, 2)

        // A leftover timer is ended where the next one starts, so touching entries are one stretch.
        let next = try addSleep(from: at(9), to: at(10))
        let two = DaySummary(entries: [next, later], day: day, now: at(12), calendar: calendar)
        XCTAssertEqual(two.sleepSeconds, 2 * 3600, accuracy: 0.001)
        XCTAssertEqual(two.sleeps, 1)
    }

    func testNeverMoreSleepThanTheDayHasHad() throws {
        let calendar = zoned("America/Los_Angeles")
        let day = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: 1)))
        let forgotten = try addSleep(from: day.addingTimeInterval(-20 * 3600), to: nil)
        let wrongWake = try addSleep(from: day.addingTimeInterval(3600), to: day.addingTimeInterval(23 * 3600))
        let backwards = try addSleep(from: day.addingTimeInterval(5 * 3600), to: day.addingTimeInterval(4 * 3600))
        let now = day.addingTimeInterval(6 * 3600)
        XCTAssertEqual(DaySummary(entries: [forgotten, wrongWake, backwards], day: day, now: now, calendar: calendar).sleepSeconds, 5 * 3600, "the forgotten one isn't running, and nobody knows when it stopped")
        XCTAssertEqual(DaySummary(entries: [wrongWake], day: day, now: now, calendar: calendar).sleepSeconds, 5 * 3600)
        XCTAssertEqual(DaySummary(entries: [backwards], day: day, now: now, calendar: calendar).sleeps, 0)
    }

    func testDaylightSavingDaysKeepTheirRealLength() throws {
        let calendar = zoned("America/Los_Angeles")
        for (month, dayOfMonth, hours) in [(3, 8, 23.0), (11, 1, 25.0)] {
            let day = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: dayOfMonth)))
            let entry = try addSleep(from: day.addingTimeInterval(-3600), to: day.addingTimeInterval(40 * 3600))
            let summary = DaySummary(entries: [entry], day: day, now: day.addingTimeInterval(48 * 3600), calendar: calendar)
            XCTAssertEqual(summary.sleepSeconds, hours * 3600, "\(month)/\(dayOfMonth)")
        }
    }

    /// Chile's clocks jump from midnight to 1 AM, so that day starts at 1.
    func testAFeedAfterADayWithNoMidnightCountsOnce() throws {
        let calendar = zoned("America/Santiago")
        let noon = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 9, day: 7, hour: 12)))
        let next = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 9, day: 8, hour: 0, minute: 30)))
        let feed = try logbook.add(EntryDraft(kind: .bottle, startedAt: next), to: baby, in: context)
        let now = next.addingTimeInterval(86_400)
        XCTAssertEqual(DaySummary(entries: [feed], day: noon, now: now, calendar: calendar).feeds, 0)
        XCTAssertEqual(DaySummary(entries: [feed], day: next, now: now, calendar: calendar).feeds, 1)
    }
}
