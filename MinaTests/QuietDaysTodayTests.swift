import CoreData
import XCTest
@testable import Mina

/// Today reads two days. With nothing in them it said "No feeds logged yet" and
/// "Tap a button above to log the first one" over a log of months.
final class QuietDaysTodayTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: now.addingTimeInterval(-90 * 86_400), in: context)
    }
    override func tearDown() { baby = nil; logbook = nil }

    private func title() -> String { TodayLog.noFeedTitle(for: baby, now: now, logbook: logbook, in: context) }

    func testALogWithNothingInItSaysSo() {
        XCTAssertEqual(title(), "No feeds logged yet")
        XCTAssertTrue(TodayLog.isNew(baby, in: context))
    }

    func testAFewDaysWithoutLoggingDoNotReadAsAnEmptyLog() throws {
        try logbook.add(EntryDraft(kind: .bottle, startedAt: now.addingTimeInterval(-3.2 * 86_400)), to: baby, in: context)
        XCTAssertTrue(TodayLog.days(try context.fetch(TodayLog.request(for: baby, now: now)), now: now).isEmpty, "none of it is on Today")
        XCTAssertEqual(title(), "Last feed logged 3 days ago")
        XCTAssertFalse(TodayLog.isNew(baby, in: context))
    }

    func testTheGapUsesTheSameFeedAsTheTitleAfterMidnight() throws {
        let midnight = Calendar.current.startOfDay(for: self.now)
        let then = midnight.addingTimeInterval(-86_400 - 600), now = midnight.addingTimeInterval(300)
        try logbook.add(EntryDraft(kind: .bottle, startedAt: then), to: baby, in: context)
        let entries = try context.fetch(TodayLog.request(for: baby, now: now))
        XCTAssertTrue(entries.isEmpty)
        let facts = TodayFacts(baby: baby, now: now, logbook: logbook, in: context)
        let goals = facts.goals(for: DaySummary(entries: entries, day: now, now: now), lastFeed: nil, custom: [.feedGap: 6])
        let gap = try XCTUnwrap(goals.first { $0.kind == .feedGap })
        XCTAssertEqual(facts.noFeedTitle, "Last feed logged 1 day ago")
        XCTAssertEqual(gap.target, 6)
        XCTAssertTrue(gap.detail.hasPrefix("24h 15m since the last feed"), gap.detail)
        XCTAssertEqual(gap.status, .short)
    }

    /// Nobody fed her here, but the log isn't new.
    func testOneThatHoldsOnlyOtherThings() throws {
        try logbook.add(EntryDraft(kind: .diaper, startedAt: now.addingTimeInterval(-3.2 * 86_400)), to: baby, in: context)
        XCTAssertEqual(title(), "No feeds logged yet")
        XCTAssertFalse(TodayLog.isNew(baby, in: context))
    }
}
