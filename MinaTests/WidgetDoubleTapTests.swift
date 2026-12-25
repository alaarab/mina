import CoreData
import XCTest
@testable import Mina

/// Mina isn't running, so nothing on the widget moves for a moment after a tap.
/// The second half of a double tap was a second bottle in her day.
final class WidgetDoubleTapTests: XCTestCase {
    private var logbook: Logbook!
    private var ada: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        ada = try logbook.createBaby(name: "Ada", birthDate: now, in: context)
    }
    override func tearDown() { ada = nil; logbook = nil }

    private func tap(_ kind: EntryKind, after seconds: Double, ml: Double = 0, diaper: DiaperKind? = nil, for baby: Baby? = nil) {
        var draft = EntryDraft(kind: kind, startedAt: now.addingTimeInterval(seconds))
        draft.amountML = ml
        draft.diaper = diaper
        logFromWidget(draft, baby: (baby ?? ada).id?.uuidString, logbook: logbook)
    }
    private func count(_ baby: Baby) -> Int { logbook.entries(for: baby, from: .distantPast, in: context).count }

    func testADoubleTapIsOneBottle() {
        tap(.bottle, after: 0, ml: 120)
        tap(.bottle, after: 0.4, ml: 120)
        XCTAssertEqual(count(ada), 1)
        XCTAssertNil(WidgetTap.problem(at: .now), "it was saved")
        tap(.bottle, after: 60, ml: 120)
        XCTAssertEqual(count(ada), 2, "a minute later it is meant")
    }

    func testPeeAndPoopAreTwoButtons() {
        tap(.diaper, after: 0, diaper: .wet)
        tap(.diaper, after: 1, diaper: .dirty)
        XCTAssertEqual(count(ada), 2)
    }

    func testABottleForEachTwin() throws {
        let bea = try logbook.createBaby(name: "Bea", birthDate: now, in: context)
        tap(.bottle, after: 0, ml: 120)
        tap(.bottle, after: 1, ml: 120, for: bea)
        XCTAssertEqual([count(ada), count(bea)], [1, 1])
    }

    func testABottleUndoneOrLoggedByThePartnerDoesNotCount() throws {
        tap(.bottle, after: 0, ml: 120)
        try logbook.delete(try XCTUnwrap(logbook.lastFeed(for: ada, in: context)), in: context)
        tap(.bottle, after: 2, ml: 120)
        XCTAssertEqual(count(ada), 1)
        logbook.lastFeed(for: ada, in: context)?.deviceID = "dads-phone"
        tap(.bottle, after: 3, ml: 120)
        XCTAssertEqual(count(ada), 2, "Today asks about two phones")
    }
}
