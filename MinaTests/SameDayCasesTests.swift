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
}
