import CoreData
import XCTest
@testable import Mina

/// Goals speak up about the baby, never about how long the app has been installed.
final class FirstDayGoalsTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private var persistence: PersistenceController!
    private let stage = Guidance.stage(forAgeDays: 10)
    private var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return result
    }

    func testProgressOnShortAndLongDays() throws {
        for (month, day, hours) in [(3, 8, 23.0), (11, 1, 25.0)] {
            let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
            let now = start.addingTimeInterval(12 * 3600)
            XCTAssertEqual(Goals.dayFraction(now: now, calendar: calendar), 12 / hours, accuracy: 0.00001)
            XCTAssertEqual(Goals.dayFraction(now: now, calendar: calendar, coveredFrom: start + 3600), 11 / hours, accuracy: 0.00001)
        }
    }

    override func setUpWithError() throws {
        persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = persistence.container.viewContext
        baby = try logbook.createBaby(name: "Test", birthDate: Date(timeIntervalSince1970: 1_750_000_000), in: context)
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute)))
    }

    private func log(_ kind: EntryKind, _ date: Date) throws {
        var draft = EntryDraft(kind: kind, startedAt: date)
        if kind == .bottle { draft.amountML = 80 }
        if kind == .diaper { draft.diaper = .wet }
        try logbook.add(draft, to: baby, in: context, save: false)
    }

    private func goals(at now: Date) -> [Goal] {
        let entries = logbook.entries(for: baby, from: .distantPast, in: context)
        let summary = DaySummary(entries: entries, day: now, now: now, calendar: calendar)
        return Goals.evaluate(summary: summary, lastFeed: summary.lastFeedAt, stage: stage, ageDays: 10, weightGrams: 3600, unit: .ounces, now: now, calendar: calendar)
    }

    private func status(_ kind: Goal.Kind, _ goals: [Goal]) -> Goal.Status? { goals.first { $0.kind == kind }?.status }

    func testInstallingAtNightRaisesNoAlarm() throws {
        let now = try at(18, 21, 30)
        XCTAssertNil(Goals.concern(goals(at: now), ageDays: 10), "nothing logged yet")
        try log(.bottle, at(18, 21, 10))
        let first = goals(at: now)
        XCTAssertNil(Goals.concern(first, ageDays: 10))
        XCTAssertFalse(first.contains { $0.status == .short || $0.status == .behind }, "\(first.map(\.detail))")
    }

    func testALongFirstDayWithOneWetDiaperStillWarns() throws {
        try log(.bottle, at(18, 7)); try log(.diaper, at(18, 8))
        let night = goals(at: try at(18, 22))
        XCTAssertEqual(status(.wet, night), .short)
        XCTAssertNotNil(Goals.concern(night, ageDays: 10))
    }

    func testFromTheSecondDayTheWholeDayCounts() throws {
        try log(.bottle, at(17, 21))
        for hour in [7, 11, 15, 19] { try log(.diaper, at(18, hour)) }
        let night = goals(at: try at(18, 22))
        XCTAssertEqual(status(.wet, night), .short, "4 wet at 10 PM of a day the log covers")
        XCTAssertNotNil(Goals.concern(night, ageDays: 10))
    }

    func testUntimedSleepIsNotShortSleep() throws {
        try log(.bottle, at(17, 9)); try log(.bottle, at(18, 9))
        let night = goals(at: try at(18, 22))
        XCTAssertEqual(status(.sleep, night), .onTrack)
        XCTAssertEqual(night.first { $0.kind == .sleep }?.detail, "none logged yet · 15h goal")
        XCTAssertTrue(Goals.spoken(night).hasSuffix("no sleep logged"), Goals.spoken(night))
    }

    func testMilkIsNotBehindBetweenMidnightAndTheFirstFeed() throws {
        try log(.bottle, at(17, 23, 45))
        XCTAssertEqual(status(.volume, goals(at: try at(18, 1, 30))), .onTrack)
        XCTAssertEqual(status(.volume, goals(at: try at(18, 9))), .behind, "no milk by 9 AM is worth saying")
    }
}
