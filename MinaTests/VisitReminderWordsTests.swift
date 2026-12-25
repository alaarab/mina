import CoreData
import UserNotifications
import XCTest
@testable import Mina

/// "2-month vaccines is coming up."
final class VisitReminderWordsTests: XCTestCase {
    private let logbook = Logbook(persistence: PersistenceController(inMemory: true))
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() { CareSchedule.remindersOn = true }
    override func tearDown() { for key in [CareSchedule.remindersKey, Quiet.hoursOnKey, Quiet.hoursStartKey, Quiet.hoursEndKey] { Prefs.defaults.removeObject(forKey: key) } }

    private func reminders() throws -> [(title: String, time: DateComponents)] {
        let day = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))
        let baby = try logbook.createBaby(name: "Mina", birthDate: day, in: context)
        return try CareSchedule.reminders(for: baby, in: context, now: day.addingTimeInterval(3600)).map {
            ($0.content.title, try XCTUnwrap($0.trigger as? UNCalendarNotificationTrigger).dateComponents)
        }
    }

    func testOneVisitIsAndVaccinesAre() throws {
        let titles = try reminders().map(\.title)
        XCTAssertTrue(titles.contains("2-month checkup is coming up"))
        XCTAssertTrue(titles.contains("2-month vaccines are coming up"))
        XCTAssertFalse(titles.contains { $0.contains("vaccines is") })
    }
}
