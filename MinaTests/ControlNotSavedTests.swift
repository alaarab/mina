import CoreData
import XCTest
@testable import Mina

/// A bottle logged from Control Center that wasn't saved looked the same as one
/// that was: only a Home or Lock Screen widget said so.
final class ControlNotSavedTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        WidgetTap.save {}   // clears what another test left
    }
    override func tearDown() {
        WidgetTap.save {}
        logbook = nil
    }

    private func values(at date: Date) -> Set<String> {
        let state = ControlState.load(logbook: logbook, context: context, now: date)
        return [state.bottleValue, state.wetValue, state.nursingValue, state.sleepValue]
    }

    func testEveryControlSaysTheLastTapWasNotSaved() throws {
        try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
        let tapped = Date.now
        WidgetTap.save(now: tapped) { throw LogbookError.viewOnly }
        XCTAssertEqual(values(at: tapped.addingTimeInterval(2)), ["Not saved. You can only view this log."])
        WidgetTap.save {}
        XCTAssertEqual(values(at: tapped.addingTimeInterval(4)).count, 4, "the next tap was saved")
    }

    /// The parent opened Mina and logged it there. Nothing would redraw the
    /// control again to take the words away.
    func testAReloadLaterOnShowsTheLogAgain() throws {
        try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
        let tapped = Date.now
        WidgetTap.save(now: tapped) { throw LogbookError.notSetUp }
        XCTAssertEqual(ControlState.load(logbook: logbook, context: context, now: tapped.addingTimeInterval(90)).sleepValue, "Awake")
        XCTAssertNotNil(WidgetTap.problem(at: tapped.addingTimeInterval(90)), "a widget still says it, and has a time to stop")
    }

    func testASleepTapWithoutALogToSaveItInSaysSo() {
        setSleepFromWidget(true, logbook: logbook)
        XCTAssertEqual(WidgetTap.problem(at: .now)?.text, "Not saved. Open Mina.")
    }
}
