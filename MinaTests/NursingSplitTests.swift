import CoreData
import XCTest
@testable import Mina

/// "left 8m · right 6m" has to add up to the session it is written under.
final class NursingSplitTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        baby = try logbook.createBaby(name: "Test", birthDate: start, in: context)
    }
    override func tearDown() { Prefs.lastNursingSide = nil }

    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    private func timer(switchedAt minutes: Double...) throws -> LogEntry {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        for minute in minutes { try logbook.switchNursingSide(entry, at: at(minute), in: context) }
        return entry
    }

    /// Hours later: "Still nursing" off, 30 min, Save.
    func testAnEndBeforeTheLastSwitchLeavesOutTheOtherSide() throws {
        let entry = try timer(switchedAt: 40)
        try logbook.update(entry, to: EntryDraft(entry: entry), stopNursingAt: at(30), in: context)
        XCTAssertEqual(entry.duration(), 30 * 60)
        XCTAssertEqual(entry.label, "left 30m")
        XCTAssertEqual(entry.side, .left)
        XCTAssertEqual(entry.title(unit: .ounces), "Nursed · left · 30m")
        XCTAssertEqual(Prefs.lastNursingSide, .left)
    }

    func testAnEndBetweenSwitchesCutsTheSideItFallsIn() throws {
        let entry = try timer(switchedAt: 10, 20, 40)
        try logbook.endNursing(entry, at: at(25), in: context)
        XCTAssertEqual(entry.label, "right 10m · left 15m")
        XCTAssertEqual(entry.side, .both)
    }

    /// The timer went on at noon and she latched at ten past, on the right.
    func testAStartCorrectedToAfterASwitchCountsFromThere() throws {
        let entry = try timer(switchedAt: 5)
        var edit = EntryDraft(entry: entry)
        edit.startedAt = at(10)
        edit.label = EntryInput.sideLog(edit.label, start: edit.startedAt, side: nil)
        try logbook.update(entry, to: edit, in: context)
        try logbook.endNursing(entry, at: at(30), in: context)
        XCTAssertEqual(entry.label, "right 20m")
        XCTAssertEqual(entry.side, .right)
    }

    func testStoppingRightAfterASwitchStillListsBoth() throws {
        let entry = try timer(switchedAt: 12)
        try logbook.endNursing(entry, at: at(12), in: context)
        XCTAssertEqual(entry.label, "left 12m · right <1m")
        XCTAssertEqual(entry.side, .both)
    }

    /// Stamps are whole seconds and starts are not.
    func testAStartBetweenSecondsAddsNothing() throws {
        let begin = start.addingTimeInterval(0.9)
        let entry = try logbook.startNursing(side: .left, for: baby, at: begin, in: context)
        try logbook.endNursing(entry, at: begin.addingTimeInterval(59.9), in: context)
        XCTAssertEqual(entry.title(unit: .ounces), "Nursed · left · <1m")
        XCTAssertEqual(entry.label, "left <1m")
    }
}
