import CoreData
import XCTest
@testable import Mina

/// The Sunday notification for a family that logs only part of her day. What
/// nobody wrote down is not a zero, and not an improvement either.
final class DigestUntimedTests: XCTestCase {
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

    private func bottles(_ days: ClosedRange<Int>) throws {
        for day in days {
            for hour in stride(from: 0, to: 24, by: 3) {
                var draft = EntryDraft(kind: .bottle, startedAt: try at(day, hour))
                draft.amountML = 90
                try logbook.add(draft, to: baby, in: context, save: false)
            }
        }
    }

    private func sleep(_ days: ClosedRange<Int>, from hour: Int = 1, minutes: Double) throws {
        for day in days {
            var draft = EntryDraft(kind: .sleep, startedAt: try at(day, hour))
            draft.endedAt = draft.startedAt.addingTimeInterval(minutes * 60)
            try logbook.add(draft, to: baby, in: context, save: false)
        }
    }

    /// As it goes out on Sunday the 20th, for the 13th to the 19th.
    private func digest() throws -> String {
        let sunday = try at(20, 19)
        return try XCTUnwrap(WeeklyDigest.message(for: WeeklyDigest.weeks(until: sunday, in: context, logbook: logbook, now: sunday, calendar: calendar), unit: .milliliters)).body
    }

    /// They tried the sleep timer for one nap last Saturday, and use it since.
    func testStartingToTimeSleepIsNotALongerStretch() throws {
        try bottles(5...19)
        try sleep(12...12, from: 13, minutes: 40)
        try sleep(13...19, minutes: 300)
        XCTAssertEqual(try digest(), "Mina this week: 56 feeds, 720 ml a day by bottle, 5h of sleep a day, longest stretch 5h.")
    }

    func testOneNapIsNotHerSleepADay() throws {
        try bottles(5...19)
        try sleep(16...16, from: 13, minutes: 40)
        let text = try digest()
        XCTAssertFalse(text.contains("of sleep a day"), text)
        XCTAssertTrue(text.contains("longest stretch 40m"), text)
    }

    /// Back to nursing after a week of bottles: she isn't drinking less.
    func testFewerBottlesAreNotLessMilk() throws {
        try bottles(5...12)
        for day in 13...19 {
            var draft = EntryDraft(kind: .nursing, startedAt: try at(day, 9))
            draft.endedAt = draft.startedAt.addingTimeInterval(900)
            try logbook.add(draft, to: baby, in: context, save: false)
        }
        XCTAssertEqual(try digest(), "Mina this week: 7 feeds. Versus last week: down 720 ml a day by bottle.")
    }

    /// Nor is there then a daily number to explain.
    func testANursedWeekWithOneNap() throws {
        for day in 14...19 { try logbook.add(EntryDraft(kind: .diaper, startedAt: try at(day, 9)), to: baby, in: context, save: false) }
        try sleep(16...16, from: 13, minutes: 40)
        XCTAssertEqual(try digest(), "Mina this week: 6 wet and 0 dirty diapers, longest stretch 40m.")
    }

    /// In the first days of a log there is no more than this to go by, and it says so.
    func testAShortWeekStillHasItsSleep() throws {
        try bottles(17...19)
        try sleep(18...19, minutes: 300)
        let text = try digest()
        XCTAssertTrue(text.contains("5h of sleep a day") && text.contains("Daily numbers are from 2 full days of logging."), text)
    }

    func testOnlySleepLoggedIsNotAWeekWithoutAFeed() throws {
        try sleep(5...19, minutes: 300)
        XCTAssertEqual(try digest(), "Mina this week: 5h of sleep a day, longest stretch 5h.")
    }

    /// Only timers nobody stopped: one ended where the next began, so there are
    /// hours on one of the two days and no finished stretch.
    func testSomethingIsAlwaysSaid() throws {
        for (day, hour) in [(15, 20), (16, 8), (17, 9)] {
            try logbook.add(EntryDraft(kind: .sleep, startedAt: try at(day, hour)), to: baby, in: context, save: false)
        }
        for entry in logbook.entries(for: baby, from: try at(1), in: context) { entry.endedAt = nil }
        XCTAssertEqual(try digest(), "Mina this week: 8h of sleep a day, one sleep of 12h, where a timer may have run on. Daily numbers are from 2 full days of logging.")
    }
}
