import CoreData
import XCTest
@testable import Mina

/// Two screens, one number.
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
}
