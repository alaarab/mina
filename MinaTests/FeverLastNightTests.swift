import CoreData
import XCTest
@testable import Mina

/// 101.1 °F at ten to midnight, and at ten past she cries. Ask put her last feed and her
/// last sleep from the log under what the Guide says about crying, and not the fever: it
/// was from yesterday.
final class FeverLastNightTests: XCTestCase {
    private let logbook = Logbook(persistence: PersistenceController(inMemory: true))
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    private func at(_ hour: Int, _ minute: Int, day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))!
    }

    func testAskHasTheFeverFromBeforeMidnight() throws {
        let birthDate = at(12, 0, day: 1), baby = try logbook.createBaby(name: "Mina", birthDate: birthDate, in: context)
        var fever = EntryDraft(kind: .temperature, startedAt: at(23, 50, day: 20))
        fever.temperatureC = 38.4
        try logbook.add(fever, to: baby, in: context)
        func find(_ now: Date) throws -> AskLatest.Found? { AskLatest.find(in: try context.fetch(LogEntry.request(for: baby, from: AskLatest.start(now: now))), birthDate: birthDate, now: now) }

        let night = try XCTUnwrap(find(at(0, 10, day: 21)))
        XCTAssertTrue(night.line.contains("temperature \(Measure.temperature(celsius: 38.4)) at \(Format.time(at(23, 50, day: 20)))"), night.line)
        XCTAssertEqual(night.advice, Guidance.feverUnderThreeMonths)
        XCTAssertNotNil(try find(at(9, 0, day: 21)), "in the morning too")
        XCTAssertNil(try find(at(14, 0, day: 21)), "by the afternoon it's yesterday's")
    }
}
