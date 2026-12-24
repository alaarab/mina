import Foundation
import XCTest
@testable import Mina

/// An entry on its own, outside any store: enough for the maths that turns a
/// list of entries into numbers, and it runs off a Mac too.
func looseEntry(_ kind: EntryKind, at start: Date, until end: Date? = nil, _ configure: (LogEntry) -> Void = { _ in }) -> LogEntry {
    let entry = LogEntry(entity: MinaModel.model.entitiesByName["LogEntry"]!, insertInto: nil)
    entry.kind = kind
    entry.startedAt = start
    entry.endedAt = end
    configure(entry)
    return entry
}

final class LogMathTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return calendar
    }()

    private func date(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    func testTotalsForAMixedDay() {
        let entries = [
            looseEntry(.bottle, at: date(9, 20, 8)) { $0.amountML = 120 },
            looseEntry(.nursing, at: date(9, 20, 11), until: date(9, 20, 11, 20)),
            looseEntry(.diaper, at: date(9, 20, 9)) { $0.diaper = .both },
            looseEntry(.diaper, at: date(9, 20, 12)) { $0.diaper = .dirty },
            looseEntry(.bottle, at: date(9, 19, 23, 59)) { $0.amountML = 90 },
        ]
        let day = DaySummary(entries: entries, day: date(9, 20, 0), now: date(9, 20, 18), calendar: calendar)
        XCTAssertEqual(day.feeds, 2)
        XCTAssertEqual(day.bottleML, 120, "last night's bottle belongs to last night")
        XCTAssertEqual(day.nursingSeconds, 20 * 60)
        XCTAssertEqual(day.wet, 1)
        XCTAssertEqual(day.dirty, 2)
        XCTAssertEqual(day.lastFeedAt, date(9, 20, 11))
    }

    /// Clocks go forward at 2 AM on 8 March 2026: that day is 23 hours long.
    func testSleepAcrossMidnightIsSplitEvenWhenTheClocksChange() {
        let night = looseEntry(.sleep, at: date(3, 7, 22), until: date(3, 8, 6))
        let before = DaySummary(entries: [night], day: date(3, 7, 12), now: date(3, 8, 12), calendar: calendar)
        let after = DaySummary(entries: [night], day: date(3, 8, 12), now: date(3, 8, 12), calendar: calendar)
        XCTAssertEqual(before.sleepSeconds, 2 * 3600)
        XCTAssertEqual(after.sleepSeconds, 5 * 3600, "midnight to 6 AM lost an hour")
    }

    func testTitlesSayWhatWasLogged() {
        let at = date(9, 20, 8)
        XCTAssertEqual(looseEntry(.bottle, at: at) { $0.amountML = 118.3 }.title(unit: .ounces), "Bottle · 4 oz")
        XCTAssertEqual(looseEntry(.nursing, at: at, until: at.addingTimeInterval(900)) { $0.side = .left }.title(unit: .ounces), "Nursed · left · 15m")
        XCTAssertEqual(looseEntry(.sleep, at: at).title(unit: .ounces, now: at.addingTimeInterval(4800)), "Sleeping · 1h 20m")
        XCTAssertEqual(looseEntry(.diaper, at: at) { $0.diaper = .both }.title(unit: .ounces), "Wet & dirty diaper")
    }

    /// CloudKit refuses a schema with a required attribute that has no default,
    /// and it only says so on a phone.
    func testEveryModelAttributeIsOptional() {
        for entity in MinaModel.model.entities {
            for property in entity.properties { XCTAssertTrue(property.isOptional, property.name) }
        }
    }
}
