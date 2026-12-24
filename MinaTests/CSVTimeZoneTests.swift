import CoreData
import XCTest
@testable import Mina

/// A doctor reads the times as the ones on the parent's clock.
final class CSVTimeZoneTests: XCTestCase {
    private func row(_ zone: String, born: DateComponents, fed: DateComponents) throws -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
        let logbook = Logbook(persistence: PersistenceController(inMemory: true))
        let context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
        baby.birthDate = try XCTUnwrap(calendar.date(from: born))   // picked on a phone in that zone, not in this one's
        var draft = EntryDraft(kind: .sleep, startedAt: try XCTUnwrap(calendar.date(from: fed)))
        draft.endedAt = draft.startedAt.addingTimeInterval(3 * 3600)
        try logbook.add(draft, to: baby, in: context)
        let text = try XCTUnwrap(String(data: Backup.csvData(baby: baby, in: context, timeZone: calendar.timeZone), encoding: .utf8))
        return text.components(separatedBy: "\r\n")[1].components(separatedBy: ",")
    }

    func testALateEveningStaysOnItsDay() throws {
        let cells = try row("America/New_York", born: DateComponents(year: 2026, month: 10, day: 20), fed: DateComponents(year: 2026, month: 12, day: 23, hour: 23, minute: 10))
        XCTAssertEqual(cells[1], "2026-10-20")
        XCTAssertEqual(cells[4], "2026-12-23T23:10:00.000-05:00")
        XCTAssertEqual(cells[5], "2026-12-24T02:10:00.000-05:00")
    }

    func testABirthdayEastOfLondonIsTheRightDay() throws {
        let cells = try row("Europe/Berlin", born: DateComponents(year: 2026, month: 7, day: 5), fed: DateComponents(year: 2026, month: 7, day: 6, hour: 1))
        XCTAssertEqual(cells[1], "2026-07-05")
        XCTAssertEqual(cells[4], "2026-07-06T01:00:00.000+02:00")
    }
}
