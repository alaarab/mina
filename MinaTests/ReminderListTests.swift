import CoreData
import UserNotifications
import XCTest
@testable import Mina

extension XCTestCase {
    /// iOS says yes to a reminder from an app that nobody has allowed any, and keeps
    /// none. The provisional permission is the one it gives without a question on screen.
    func allowNotifications() async throws {
        let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .provisional])
        XCTAssertTrue(allowed, "or nothing below says anything about iOS")
    }
}

/// "Reminder at 3:12 AM" on Today is read from the list iOS keeps, straight
/// after setting it. On a simulator this asks iOS itself whether that works.
@MainActor
final class ReminderListTests: XCTestCase {
    private var logbook: Logbook!

    override func setUp() async throws {
        Prefs.defaults.set(true, forKey: Reminders.feedKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
    }

    override func tearDown() async throws {
        Prefs.defaults.removeObject(forKey: Reminders.feedKey)
        logbook = nil
    }

    func testTheReminderIsInTheListOnceItIsSetAndSetAgain() async throws {
        try await allowNotifications()

        let now = Date.now, context = logbook.persistence.container.viewContext
        let mina = try logbook.createBaby(name: "Mina", birthDate: now.addingTimeInterval(-20 * 86_400), in: context)
        let feeds = try [1.0, 4, 7, 10].map { try logbook.add(EntryDraft(kind: .bottle, startedAt: now.addingTimeInterval(-$0 * 3600)), to: mina, in: context) }
        var last: Date?
        for minutes in [60.0, 30, 0] {
            feeds[0].startedAt = now.addingTimeInterval(-minutes * 60)
            try context.save()
            let baby = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, for: mina, now: now))
            await Reminders.scheduleFeeds([baby], forgetting: [], now: now)
            let pending = await Reminders.pending()
            let set = try XCTUnwrap(Reminders.scheduled(for: baby.babyID, among: pending, now: now), "fed \(minutes) minutes ago")
            XCTAssertGreaterThan(set.date, last ?? now)
            last = set.date
            if minutes == 0 { await Reminders.scheduleFeeds([], forgetting: [baby.babyID], now: now) }
        }
    }

    /// iOS removes in its own time: the new reminder, by the same name, could go with it.
    func testAReminderIsReplacedAndNeverRemovedFirst() async throws {
        XCTAssertEqual(Reminders.unwanted(["mina", "bea"], besides: ["next-feed.mina"]), ["next-feed", "next-feed.bea"])
        XCTAssertEqual(Reminders.unwanted(["mina"], besides: []), ["next-feed", "next-feed.mina"])
    }
}
