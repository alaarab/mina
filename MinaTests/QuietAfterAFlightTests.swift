import CoreData
import XCTest
@testable import Mina

/// "Until 7 AM", quiet hours and the block about the time a phone was off, when the phone has
/// been flown somewhere else in between.
final class QuietAfterAFlightTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let keys = [Prefs.nameKey, WhileOff.key, Quiet.untilKey, Quiet.morningAfterKey, Quiet.pausedAtKey, Quiet.hoursOnKey, Quiet.hoursStartKey, Quiet.hoursEndKey, Quiet.hoursSkippedUntilKey]
    private let zone = NSTimeZone.default
    private let london = QuietAfterAFlightTests.calendar("Europe/London"), newYork = QuietAfterAFlightTests.calendar("America/New_York")
    private let west = QuietAfterAFlightTests.calendar("America/Los_Angeles"), berlin = QuietAfterAFlightTests.calendar("Europe/Berlin")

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

    /// Tapped at the gate at 7 PM. It ended at noon in London, and nothing rang all morning.
    func testUntilSevenIsSevenWhereSheIs() throws {
        NSTimeZone.default = newYork.timeZone
        Quiet.pause(.morning, now: at(0, 19, by: newYork))
        XCTAssertEqual(Quiet.end(now: at(0, 20, by: newYork), calendar: newYork), at(1, 7, by: newYork))
        XCTAssertTrue(Quiet.isQuiet(at: at(1, 6, 59), calendar: london))
        XCTAssertFalse(Quiet.isQuiet(at: at(1, 7), calendar: london))
        XCTAssertEqual(Quiet.end(now: at(1, 5), calendar: london), at(1, 7))
        NSTimeZone.default = london.timeZone
        XCTAssertEqual(Quiet.label(now: at(1, 5), calendar: london), "Quiet until \(Format.time(at(1, 7)))")
        // West of there it is 4 AM, and sooner is the safe side.
        XCTAssertEqual(Quiet.end(now: at(0, 23, by: west), calendar: west), at(1, 7, by: newYork))
    }

    func testAPauseOfThreeHoursIsThreeHours() {
        Quiet.pause(.morning, now: at(0, 19, by: newYork))
        Quiet.pause(.threeHours, now: at(1, 5))
        XCTAssertEqual(Quiet.end(now: at(1, 6), calendar: london), at(1, 8), "though an earlier one was until 7")
        Quiet.pause(.indefinite, now: at(1, 6))
        XCTAssertEqual(Quiet.end(now: at(4, 6), calendar: london), .distantFuture)
        Quiet.resume(now: at(4, 7), calendar: london)
        XCTAssertNil(Quiet.until)
    }

    /// Alerts back on at 11 PM for that night. In Los Angeles they went off again at 4 AM.
    func testANightWithAlertsOnIsAWholeOne() {
        (Quiet.hoursOn, Quiet.hoursStart, Quiet.hoursEnd) = (true, 22 * 60, 7 * 60)
        Quiet.resume(now: at(0, 23, by: newYork), calendar: newYork)
        for hour in [0, 3, 5, 6] { XCTAssertFalse(Quiet.isQuiet(at: at(1, hour, 30, by: west), calendar: west), "\(hour):30 AM") }
        XCTAssertTrue(Quiet.isQuiet(at: at(1, 22, by: west), calendar: west), "the next is quiet again")
        for hour in [5, 9] { XCTAssertFalse(Quiet.isQuiet(at: at(1, hour), calendar: london)) }
        XCTAssertTrue(Quiet.isQuiet(at: at(1, 23), calendar: london))
    }

    // MARK: While you were off

    /// Quiet from 10 PM to 7 AM at home. They land at noon, 7 AM in New York, and the block
    /// had the night from 10 PM to 7 AM there.
    func testTheNightBeforeTheFlightIsTheOneThatIsTold() throws {
        (Quiet.hoursOn, Quiet.hoursStart, Quiet.hoursEnd) = (true, 22 * 60, 7 * 60)
        var noted = WhileOff()
        noted.look(at: baby, now: at(0, 20), calendar: london)
        noted.look(at: baby, now: at(1, 14), calendar: newYork)
        XCTAssertEqual(noted.notes[baby.id!.uuidString]?.last, WhileOff.Stretch(from: at(0, 22), to: at(1, 7)))
        noted.look(at: baby, now: at(1, 8, by: newYork).addingTimeInterval(86_400), calendar: newYork)
        XCTAssertEqual(noted.notes[baby.id!.uuidString]?.last?.to, at(2, 7, by: newYork), "and the next is New York's")
    }

    /// Kim's shift is by her clock at home. In Berlin that is 8 AM to 1 PM.
    func testAShiftAtHomeForWhoeverIsAway() throws {
        baby.shiftsJSON = String(decoding: try JSONEncoder().encode([
            ShiftBlock(name: "Sam", deviceID: Prefs.deviceID, startMinute: 21 * 60, endMinute: 2 * 60, zone: "America/New_York"),
            ShiftBlock(name: "Kim", deviceID: "kims-phone", startMinute: 2 * 60, endMinute: 7 * 60, zone: "America/New_York"),
        ]), as: UTF8.self)
        var noted = WhileOff()
        noted.look(at: baby, now: at(0, 14, by: berlin), calendar: berlin)
        noted.look(at: baby, now: at(1, 20, by: berlin), calendar: berlin)
        XCTAssertEqual(noted.notes[baby.id!.uuidString]?.last, WhileOff.Stretch(from: at(1, 8, by: berlin), to: at(1, 13, by: berlin)))
    }

    /// What was noted before there was a time zone in it.
    func testANoteWithoutAZone() throws {
        let saved = #"{"notes":{"A":{"at":0,"plan":"logs, none"}}}"#
        XCTAssertEqual(WhileOff.read(saved).notes["A"]?.plan, "logs, none")
    }
}
