import CoreData
import XCTest
@testable import Mina

/// A birthday is a day, saved as a moment. Midnight where it was entered is
/// still the evening before for whoever flies west with the log.
final class BirthdayTests: XCTestCase {
    private func calendar(_ zone: String, _ identifier: Calendar.Identifier = .gregorian) throws -> Calendar {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, in calendar: Calendar) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)))
    }

    private func day(_ date: Date, in calendar: Calendar) -> [Int?] {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return [parts.year, parts.month, parts.day]
    }

    private let zones = ["Pacific/Honolulu", "America/Anchorage", "America/Los_Angeles", "America/New_York", "America/St_Johns", "America/Santiago",
                         "Europe/London", "Africa/Cairo", "Asia/Kolkata", "Asia/Kathmandu", "Asia/Tokyo", "Australia/Adelaide", "Pacific/Auckland"]
    private lazy var later = Date(timeIntervalSince1970: 1_900_000_000)

    /// Her birthday, her age and every visit, on each phone, wherever it was entered.
    func testItIsTheSameDayInEveryZone() throws {
        for entered in try zones.map({ try calendar($0) }) {
            for step in 0..<40 {
                let picked = try XCTUnwrap(entered.date(byAdding: .day, value: step * 19, to: try date(2026, 1, 8, in: entered)))
                let saved = ChildAge.birthday(picked: picked, now: later, calendar: entered)
                let born = day(picked, in: entered)
                for here in try zones.map({ try calendar($0) }) {
                    let place = "\(born) entered in \(entered.timeZone.identifier), read in \(here.timeZone.identifier)"
                    XCTAssertEqual(day(saved, in: here), born, place)
                    let midnight = here.startOfDay(for: saved)
                    XCTAssertEqual(ChildAge.days(birthDate: saved, on: midnight.addingTimeInterval(30 * 3600), calendar: here), 1, place)
                    for item in CareSchedule.items {
                        XCTAssertEqual(day(item.due(from: saved, calendar: here), in: here), day(item.due(from: midnight, calendar: here), in: here), "\(item.title), \(place)")
                    }
                }
            }
        }
    }

    /// Entered in New York and read as the 9th in Los Angeles, then set to the
    /// 10th there. The picker leaves the time at 9 PM, which at home was the 11th.
    func testACorrectionOnATripIsRightAtHome() throws {
        let home = try calendar("America/New_York")
        for (zone, shown) in [("America/Los_Angeles", 21), ("Asia/Tokyo", 13)] {
            let there = try calendar(zone)
            let saved = ChildAge.birthday(picked: try date(2026, 3, 10, shown, in: there), now: later, calendar: there)
            for calendar in [there, home] { XCTAssertEqual(day(saved, in: calendar), [2026, 3, 10], zone) }
        }
    }

    /// The picker ends at now, and no phone should read "Arriving soon".
    func testABabyBornTodayIsNotBornLaterToday() throws {
        let newYork = try calendar("America/New_York")
        let midnight = try date(2026, 3, 10, in: newYork)
        for minutes in stride(from: 0, to: 1440, by: 15) {
            let now = midnight.addingTimeInterval(Double(minutes) * 60)
            let saved = ChildAge.birthday(picked: now, now: now, calendar: newYork)
            XCTAssertLessThanOrEqual(saved, now)
            XCTAssertEqual(day(saved, in: newYork), [2026, 3, 10])
            if minutes < 390 { XCTAssertEqual(saved, midnight) } else { XCTAssertNotEqual(saved, midnight) }
        }
    }

    func testWhereNoMomentFitsItIsMidnightHere() throws {
        for zone in ["Pacific/Pago_Pago", "Pacific/Chatham", "Pacific/Kiritimati"] {
            let here = try calendar(zone)
            let midnight = try date(2026, 1, 10, in: here)
            XCTAssertEqual(ChildAge.birthday(picked: midnight.addingTimeInterval(9 * 3600), now: later, calendar: here), midnight, zone)
        }
    }

    /// Picking the day it already is changes nothing, on either phone.
    func testSavingItAgainChangesNothing() throws {
        let saved = ChildAge.birthday(picked: try date(2026, 3, 10, in: try calendar("America/New_York")), now: later, calendar: try calendar("America/New_York"))
        for zone in zones { XCTAssertEqual(ChildAge.birthday(picked: saved, now: later, calendar: try calendar(zone)), saved, zone) }
    }

    func testAPhoneThatCountsOtherYears() throws {
        let gregorian = try calendar("Asia/Bangkok")
        let picked = try date(2026, 3, 10, in: gregorian)
        for identifier in [Calendar.Identifier.buddhist, .japanese] {
            let saved = ChildAge.birthday(picked: picked, now: later, calendar: try calendar("Asia/Bangkok", identifier))
            XCTAssertEqual(saved, ChildAge.birthday(picked: picked, now: later, calendar: gregorian))
        }
    }

    // MARK: Where it is saved

    func testANewLogIsSavedWithIt() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true))
        let context = logbook.persistence.container.viewContext
        let picked = Calendar.current.startOfDay(for: Date.now.addingTimeInterval(-40 * 86_400))
        let baby = try logbook.createBaby(name: "Mina", birthDate: picked, in: context)
        XCTAssertEqual(baby.birthDate, ChildAge.birthday(picked: picked))
        XCTAssertEqual(baby.ageDays(), 40)
    }

    /// Nobody picked this one here: read as a day in Los Angeles it would turn
    /// into the 9th for good.
    func testABirthdayFromABackupIsLeftAsItIs() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true))
        let context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
        let midnight = try date(2026, 3, 10, in: try calendar("America/New_York"))
        baby.birthDate = midnight
        let file = try Backup.exportData(baby: baby, in: context)
        baby.birthDate = nil
        _ = try Backup.importData(file, into: baby, in: context)
        XCTAssertEqual(baby.birthDate, midnight)
    }
}
