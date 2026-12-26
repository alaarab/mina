import CoreData
import UserNotifications
import XCTest
@testable import Mina

/// "Mina is probably getting hungry. Last feed was 3h ago" came at 3:00, and she
/// was fed at 3:10. At 6 it was still on the Lock Screen, for whoever gets up next.
final class ReminderOverTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        Prefs.defaults.set(true, forKey: Reminders.feedKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: at(0).addingTimeInterval(-20 * 86_400), in: context)
        for hours in [9.0, 6, 3, 0] { try bottle(at(0).addingTimeInterval(-hours * 3600)) }
    }

    override func tearDown() {
        Prefs.defaults.removeObject(forKey: Reminders.feedKey)
        Quiet.until = nil
        (baby, logbook) = (nil, nil)
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    @discardableResult
    private func bottle(_ date: Date) throws -> LogEntry { try logbook.add(EntryDraft(kind: .bottle, startedAt: date), to: baby, in: context) }

    private func look(_ now: Date) throws -> (set: Int, over: [String]) {
        let outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: now))
        let requests = Reminders.requests(for: [outlook], now: now)
        return (requests.set.count, requests.over)
    }

    func testAnEntryAfterThePredictionIsSpentStillLeavesTheReminderToRemove() throws {
        XCTAssertEqual(try look(at(0, 5)).set, 1)
        try logbook.add(EntryDraft(kind: .diaper, startedAt: at(6, 5)), to: baby, in: context)
        let spent = try look(at(6, 5))
        XCTAssertEqual(spent.set, 0)
        XCTAssertEqual(spent.over, [])
        try bottle(at(6, 10))
        XCTAssertEqual(try look(at(6, 11)).over, ["next-feed.\(baby.id!.uuidString)"])
        XCTAssertEqual(try look(at(6, 12)).over, [])
    }

    func testTheOneThatCameGoesOnceSheIsFed() throws {
        let name = "next-feed.\(baby.id!.uuidString)"
        XCTAssertEqual(try look(at(0, 5)).set, 1)
        try bottle(at(0, 2))
        XCTAssertEqual(try look(at(0, 6)).over, [], "it hasn't come yet")
        XCTAssertEqual(try look(at(3, 5)).over, [], "she hasn't been fed")
        Quiet.until = at(4)
        XCTAssertEqual(try look(at(3, 6)).over, [], "nor has she when the phone is quiet")
        Quiet.until = nil
        try bottle(at(3, 10))
        let fed = try look(at(3, 11))
        XCTAssertEqual(fed.over, [name])
        XCTAssertEqual(fed.set, 1, "and the next one is set")
        XCTAssertEqual(try look(at(3, 12)).over, [], "once")
    }
}
