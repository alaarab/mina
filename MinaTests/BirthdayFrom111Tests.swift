import CoreData
import XCTest
@testable import Mina

/// 1.1.1 saved her birthday as midnight, and further west that is the day before.
final class BirthdayFrom111Tests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let keys = [Prefs.nameKey, TimesHere.key]
    private let zone = NSTimeZone.default
    private let london = BirthdayFrom111Tests.calendar("Europe/London"), newYork = BirthdayFrom111Tests.calendar("America/New_York")
    private let west = BirthdayFrom111Tests.calendar("America/Los_Angeles"), berlin = BirthdayFrom111Tests.calendar("Europe/Berlin")

    override func setUpWithError() throws {
        for key in keys { Prefs.defaults.removeObject(forKey: key) }
        Prefs.defaults.set("Sam", forKey: Prefs.nameKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: Date(timeIntervalSince1970: 1_770_000_000), in: context)
    }

    override func tearDown() {
        NSTimeZone.default = zone
        for key in keys { Prefs.defaults.removeObject(forKey: key) }
        (baby, logbook) = (nil, nil)
    }

    private static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }
    /// Day 0 is June 10, by London's clock unless another is named.
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, by calendar: Calendar? = nil) -> Date {
        (calendar ?? london).date(from: DateComponents(year: 2026, month: 6, day: 10 + day, hour: hour, minute: minute))!
    }

    private func settle(_ here: Calendar, isShared: Bool = false, isHome: Bool = true) throws {
        try baby.settleBirthday(in: context, isShared: isShared, isHome: isHome, now: at(0, 12), calendar: here)
    }

    func testABirthdayFrom111IsTheSameDayEverywhere() throws {
        baby.birthDate = at(-40, 0, by: berlin)   // May 1
        XCTAssertEqual(ChildAge.days(birthDate: baby.birthDate!, on: at(0, 12), calendar: london), 41, "a day too old")
        try settle(berlin)
        for here in [berlin, london, newYork, west, Self.calendar("Asia/Tokyo")] {
            let parts = here.dateComponents([.month, .day], from: baby.birthDate!)
            XCTAssertEqual([parts.month, parts.day], [5, 1], here.timeZone.identifier)
        }
        let settled = baby.birthDate
        try settle(berlin)
        XCTAssertEqual(baby.birthDate, settled)
    }

    func testWhatIsLeftAsItIs() throws {
        let midnight = at(-40, 0, by: newYork)
        baby.birthDate = midnight
        try settle(west)
        XCTAssertEqual(baby.birthDate, midnight, "not midnight there: it can't be told which day was meant")
        try settle(newYork, isHome: false)
        XCTAssertEqual(baby.birthDate, midnight, "on a trip")
        try settle(newYork, isShared: true)
        XCTAssertEqual(baby.birthDate, midnight, "whoever shares it knows better")
        // Born today, before 10:30 in London: that is still to come.
        baby.birthDate = at(0, 0)
        try baby.settleBirthday(in: context, isShared: false, isHome: true, now: at(0, 9), calendar: london)
        XCTAssertEqual(baby.birthDate, at(0, 0))
    }
}
