import CoreData
import UserNotifications
import XCTest
@testable import Mina

/// "2-month vaccines is coming up", at 9 in the morning, to a parent who has the
/// nights and sleeps until 11.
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

    @MainActor
    func testChangingQuietHoursReschedulesTheSameVisit() throws {
        let day = Calendar.current.startOfDay(for: .now)
        let baby = try logbook.createBaby(name: "Mina", birthDate: day, in: context)
        let visit = try XCTUnwrap(CareSchedule.reminders(for: baby, in: context).last).identifier
        var hours: [Int] = []
        func changed(_ on: Bool? = nil) {
            SettingsView.quietHoursChanged(in: context, switchedOn: on) { context in
                let request = CareSchedule.reminders(for: baby, in: context).first { $0.identifier == visit }
                if let trigger = request?.trigger as? UNCalendarNotificationTrigger, let hour = trigger.dateComponents.hour { hours.append(hour) }
            }
        }
        (Quiet.hoursStart, Quiet.hoursEnd, Quiet.hoursOn) = (8 * 60, 11 * 60, true)
        changed(true)
        Quiet.hoursStart = 10 * 60
        changed()
        Quiet.hoursStart = 8 * 60
        changed()
        Quiet.hoursEnd = 12 * 60
        changed()
        Quiet.hoursOn = false
        changed(false)
        XCTAssertEqual(hours, [11, 9, 11, 12, 9])
    }

    func testItWaitsForTheEndOfQuietHours() throws {
        XCTAssertEqual(Set(try reminders().map(\.time.hour)), [9])
        Prefs.defaults.set(true, forKey: Quiet.hoursOnKey)
        XCTAssertEqual(Set(try reminders().map(\.time.hour)), [9], "from 10 PM to 7 AM")
        (Quiet.hoursStart, Quiet.hoursEnd) = (4 * 60, 11 * 60 + 30)
        let late = try reminders()
        XCTAssertEqual(Set(late.map(\.time.hour)), [11])
        XCTAssertEqual(Set(late.map(\.time.minute)), [30])
        let baby = try XCTUnwrap(context.fetch(Baby.request()).first), first = try XCTUnwrap(CareSchedule.upcoming(birthDate: baby.birthDate!, now: baby.birthDate!).first)
        let ten = Calendar.current.date(bySettingHour: 10, minute: 0, second: 0, of: first.fire)!
        XCTAssertEqual(CareSchedule.upcoming(birthDate: baby.birthDate!, now: ten).first?.item.id, first.item.id, "a feed logged at 10 sets them again, and this one is still to come")
        (Quiet.hoursStart, Quiet.hoursEnd) = (8 * 60, 8 * 60)
        XCTAssertEqual(Set(try reminders().map(\.time.hour)), [9], "no hours at all")
    }
}
