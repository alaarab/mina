import CoreData
import XCTest
@testable import Mina

/// The line over Today's list when the clock of this phone isn't the one a parent has in mind.
final class TimesHereTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let keys = [Prefs.nameKey, TimesHere.key]
    private let zone = NSTimeZone.default
    private let london = TimesHereTests.calendar("Europe/London"), newYork = TimesHereTests.calendar("America/New_York")
    private let west = TimesHereTests.calendar("America/Los_Angeles"), berlin = TimesHereTests.calendar("Europe/Berlin")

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
    @discardableResult
    private func log(_ kind: EntryKind, _ date: Date) throws -> LogEntry { try logbook.add(EntryDraft(kind: kind, startedAt: date), to: baby, in: context) }
    private var entries: [LogEntry] { (try? context.fetch(LogEntry.request()))?.sorted { $0.startedAt! > $1.startedAt! } ?? [] }

    private func line(_ now: Date, _ here: Calendar) -> String? {
        TimesHere.line(for: baby, among: entries, noted: TimesHere.read(Prefs.defaults.string(forKey: TimesHere.key)), now: now, calendar: here)
    }
    private func time(_ date: Date, _ calendar: Calendar) -> String { date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: calendar.timeZone)) }

    func testTheDayAfterAFlight() throws {
        TimesHere.look(now: at(-3, 12, by: newYork), zone: newYork.timeZone)
        try log(.bottle, at(0, 23, by: newYork))
        XCTAssertNil(line(at(0, 23, 30, by: newYork), newYork))
        TimesHere.look(now: at(1, 8), zone: london.timeZone)
        try log(.bottle, at(1, 8, 5))
        let said = "Times are by the clock here now: \(time(at(0, 23, by: newYork), newYork)) in New York is \(time(at(1, 4), london))."
        XCTAssertEqual(line(at(1, 8, 10), london), said)
        TimesHere.look(now: at(1, 20), zone: london.timeZone)
        XCTAssertEqual(line(at(2, 7, 59), london), said)
        XCTAssertNil(line(at(2, 8), london))
    }

    func testNothingIsSaidAtHome() throws {
        try log(.bottle, at(0, 9))
        TimesHere.look(now: at(0, 10), zone: london.timeZone)
        XCTAssertNil(line(at(0, 10), london), "the first time Mina looks")
        TimesHere.look(now: at(0, 12), zone: Self.calendar("Europe/Dublin").timeZone)
        XCTAssertNil(line(at(0, 12), london), "another name, and the same clock")
        for day in [-200, 170] { TimesHere.look(now: at(day, 12), zone: london.timeZone) }
        XCTAssertNil(line(at(170, 12), london), "nor in winter")
    }

    func testNothingIsSaidWithNothingFromBefore() {
        TimesHere.look(now: at(-3, 12), zone: newYork.timeZone)
        TimesHere.look(now: at(1, 8), zone: london.timeZone)
        XCTAssertNil(line(at(1, 9), london))
    }

    /// Kim is in Berlin, for longer than a day.
    func testAParentWhoIsAway() throws {
        baby.shiftsJSON = String(decoding: try JSONEncoder().encode([ShiftBlock(name: "Sam", deviceID: Prefs.deviceID, startMinute: 21 * 60, endMinute: 2 * 60, zone: "America/New_York")]), as: UTF8.self)
        let now = at(4, 15, 15, by: berlin)
        XCTAssertEqual(line(now, berlin), "Times are by this phone's clock. Mina was last logged where it is \(time(at(4, 9, 15, by: newYork), newYork)), and her shifts go by that. While you are away from her, whoever has her can tap “I'm on”.")
        XCTAssertEqual(TimesHere.shiftsLine(for: baby, now: now, calendar: berlin), "These times are by the clock where Mina was last logged. It is \(time(at(4, 9, 15, by: newYork), newYork)) there.")
        for home in [newYork, Self.calendar("America/Toronto")] {
            XCTAssertNil(line(now, home))
            XCTAssertNil(TimesHere.shiftsLine(for: baby, now: now, calendar: home))
        }
        Prefs.defaults.set("Grandma", forKey: Prefs.nameKey)
        baby.shiftsJSON = baby.shiftsJSON?.replacingOccurrences(of: Prefs.deviceID, with: "sams-phone")
        XCTAssertFalse(try XCTUnwrap(line(now, berlin)).contains("I'm on"), "nobody waits for hers")
    }

    func testTwoWeeksInOnePlaceIsHome() {
        XCTAssertFalse(TimesHere.isHome(now: at(0, 12)))
        TimesHere.look(now: at(0, 12), zone: london.timeZone)
        TimesHere.look(now: at(10, 12), zone: london.timeZone)
        XCTAssertFalse(TimesHere.isHome(now: at(13, 12)))
        XCTAssertTrue(TimesHere.isHome(now: at(14, 12)))
        TimesHere.look(now: at(20, 12), zone: newYork.timeZone)
        XCTAssertFalse(TimesHere.isHome(now: at(21, 12)))
    }
}
