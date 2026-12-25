import CoreData
import XCTest
@testable import Mina

/// What Today is given for a newborn, from the log to the row and the message under it, the way the screen asks.
final class NewbornOnTodayTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() { logbook = Logbook(persistence: PersistenceController(inMemory: true)) }
    override func tearDown() { logbook = nil }

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 15) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))! }

    private func today(_ baby: Baby, at now: Date) -> (goals: [Goal], concern: String?) {
        let entries = logbook.entries(for: baby, from: at(0, day: 14), in: context).sorted { $0.startedAt! > $1.startedAt! }
        let facts = TodayFacts(baby: baby, now: now, logbook: logbook, in: context), newborn = NewbornLog(entries, now: now), summary = DaySummary(entries: entries, day: now, now: now)
        let goals = facts.goals(for: summary, lastFeed: entries.first { $0.kind.isFeed }?.startedAt, newborn: newborn, custom: [:])
        return (goals, facts.concern(goals, summary: summary, newborn: newborn))
    }

    /// Leo, on bottles, five days old: 9% down, one stool and one wet diaper all day.
    func testAllOfItGetsThere() throws {
        let leo = try logbook.createBaby(name: "Leo", birthDate: at(4, day: 11), in: context), now = at(21, 30)
        func log(_ kind: EntryKind, _ date: Date, _ configure: (inout EntryDraft) -> Void = { _ in }) throws {
            var draft = EntryDraft(kind: kind, startedAt: date)
            configure(&draft)
            try logbook.add(draft, to: leo, in: context)
        }
        try log(.growth, at(5, day: 11)) { $0.weightGrams = 3500 }
        try log(.growth, at(10, day: 14)) { $0.weightGrams = 3185 }
        for hour in stride(from: 2, to: 21, by: 3) { try log(.bottle, at(hour)) { $0.amountML = 45 }; try log(.bottle, at(hour, day: 14)) { $0.amountML = 45 } }
        for hour in [6, 14] { try log(.diaper, at(hour, day: 14)) { $0.diaper = .wet } }
        try log(.diaper, at(3)) { $0.diaper = .both }

        let shown = today(leo, at: now)
        XCTAssertEqual(shown.goals.first { $0.kind == .dirty }?.detail, "1 today · 1 or more on formula, 3 or more on breast milk")
        XCTAssertEqual(shown.concern?.components(separatedBy: "\n").map { String($0.prefix(47)) }, ["1 wet diaper logged today, day 5. Fewer than 3 i", "Weighed yesterday: 9% under birth weight. That "].map { String($0.prefix(47)) })
        XCTAssertEqual(today(leo, at: at(12)).concern?.hasPrefix("Weighed yesterday"), true, "the day isn't over")
    }

    func testAnOlderBabyIsAsBefore() throws {
        let mia = try logbook.createBaby(name: "Mia", birthDate: at(4, day: 15).addingTimeInterval(-60 * 86_400), in: context), now = at(9)
        var draft = EntryDraft(kind: .diaper, startedAt: at(20, day: 14))
        draft.diaper = .wet
        try logbook.add(draft, to: mia, in: context)
        let shown = today(mia, at: now)
        XCTAssertNil(shown.concern)
        XCTAssertEqual(shown.goals.first { $0.kind == .wet }?.detail, "0 of 6 · a bit behind")
    }
}
