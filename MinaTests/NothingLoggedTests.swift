import CoreData
import XCTest
@testable import Mina

/// What was left of the places where Mina said two things about the same day.
final class NothingLoggedTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current
    /// Thursday the 24th, noon.
    private var now: Date { at(24, 12) }

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        // Ten weeks old.
        baby = try logbook.createBaby(name: "Mina", birthDate: at(-46, 0), in: context)
    }

    override func tearDown() { (logbook, baby) = (nil, nil) }

    private func at(_ day: Int, _ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour))! }

    @discardableResult
    private func log(_ kind: EntryKind, _ start: Date, ml: Double = 0) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: start)
        draft.amountML = ml
        return try logbook.add(draft, to: baby, in: context, save: false)
    }

    private var today: DaySummary { DaySummary(entries: logbook.entries(for: baby, from: at(24, 0), in: context), day: now, now: now) }

    /// She refused it. The tile said "1" and under it "nothing yet".
    func testARefusedBottleIsAFeedOfNothing() throws {
        XCTAssertEqual(today.feedDetail(unit: .ounces), "nothing yet")
        try log(.bottle, at(24, 8))
        XCTAssertEqual(today.feedDetail(unit: .ounces), "0 oz")
        XCTAssertEqual(today.feedDetail(unit: .milliliters), "0 ml")
        try log(.nursing, at(24, 9))
        XCTAssertEqual(today.feedDetail(unit: .ounces), "1 nursed")
        try log(.bottle, at(24, 10), ml: 3 * VolumeUnit.millilitersPerOunce)
        XCTAssertEqual(today.feedDetail(unit: .ounces), "3 oz · 1 nursed")
    }
}
