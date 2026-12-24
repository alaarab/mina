import CoreData
import XCTest
@testable import Mina

/// Sleep and nursing timers, including the untidy cases: more than two side
/// switches, two phones timing the same thing, and a timer nobody stopped.
final class RunningTimerTests: XCTestCase {
    private var persistence: PersistenceController!
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = persistence.container.viewContext
        baby = try logbook.createBaby(name: "Test", birthDate: start, in: context)
    }

    private func after(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    // MARK: Side switches

    func testEverySwitchGoesToTheOtherSide() throws {
        let entry = try logbook.startNursing(side: .right, for: baby, at: start, in: context)
        for (minute, side) in [(5.0, NursingSide.left), (15, .right), (18, .left), (20, .right)] {
            try logbook.switchNursingSide(entry, at: after(minute), in: context)
            XCTAssertEqual(ControlState.currentSide(of: entry), side, "at \(minute) minutes")
        }
        try logbook.endNursing(entry, at: after(30), in: context)
        // Right 0–5, 15–18 and 20–30; left 5–15 and 18–20.
        XCTAssertEqual(entry.label, "left 12m · right 18m")
        XCTAssertEqual(entry.side, .both)
        XCTAssertEqual(Prefs.lastNursingSide, .right)
        XCTAssertEqual(Prefs.suggestedNursingSide, .left)
    }
}
