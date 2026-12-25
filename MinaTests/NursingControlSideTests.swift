import CoreData
import XCTest
@testable import Mina

/// The Nursing button in Control Center says "Start on the left". iOS can be behind
/// with drawing it, as with the amount on the bottle button.
final class NursingControlSideTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
    }
    override func tearDown() {
        (baby, logbook) = (nil, nil)
        Prefs.lastNursingSide = nil
    }

    private var running: LogEntry? { logbook.currentNursing(for: baby, in: context) }

    func testItStartsOnTheSideItSaid() throws {
        Prefs.lastNursingSide = .right
        let drawn = ControlState.load(logbook: logbook, context: context)
        XCTAssertEqual(drawn.nursingValue, "Start on the left")
        // The partner's phone sends a feed that finished on the left.
        Prefs.lastNursingSide = .left
        setNursingFromWidget(true, side: drawn.suggestedSide, logbook: logbook)
        XCTAssertEqual(running?.side, .left)
        setNursingFromWidget(true, side: .right, logbook: logbook)
        XCTAssertEqual(running?.side, .left, "it runs already")
        setNursingFromWidget(false, side: .right, logbook: logbook)
        XCTAssertNil(running)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 1)
    }

    /// A button drawn before the update doesn't say, nor one with "Start nursing".
    func testWithoutASideItIsTheOneSuggestedNow() throws {
        Prefs.lastNursingSide = .left
        setNursingFromWidget(true, side: nil, logbook: logbook)
        XCTAssertEqual(running?.side, .right)
    }
}
