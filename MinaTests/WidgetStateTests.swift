import CoreData
import XCTest
@testable import Mina

/// What the widgets and controls say when there is no log to show, more than one
/// baby, or a tap that wasn't saved.
final class WidgetStateTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    private struct Full: Error {}

    override func setUp() {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        WidgetTap.save {}   // clears what another test left
    }
    override func tearDown() {
        WidgetTap.save {}
        logbook = nil
    }

    // MARK: No log

    func testControlsWithoutALogDoNotSayAwake() {
        let state = ControlState.load(logbook: logbook, context: context)
        XCTAssertEqual(state.sleepValue, "Open Mina")
        XCTAssertEqual(state.nursingValue, "Open Mina")
        XCTAssertEqual(state.bottleValue, "Open Mina")
    }

    func testALogThatIsNotOpenYetIsNotCalledEmpty() {
        XCTAssertNotEqual(WidgetTimeline.notice(logOpened: false), WidgetTimeline.notice(logOpened: true))
        XCTAssertLessThanOrEqual(WidgetTimeline.retryAfter, 15 * 60)
    }

    // MARK: Twins

    func testNamesTheBabyOnlyWhenThereIsMoreThanOne() throws {
        let olivia = try logbook.createBaby(name: "Olivia", birthDate: .now, in: context)
        XCTAssertNil(logbook.nameToShow(for: olivia, in: context))
        XCTAssertEqual(ControlState.load(logbook: logbook, context: context).sleepValue, "Awake")

        // The same baby in a private log and in the partner's shared one.
        try logbook.createBaby(name: "olivia", birthDate: .now, in: context)
        XCTAssertNil(logbook.nameToShow(for: olivia, in: context))

        try logbook.createBaby(name: "Emma", birthDate: .now, in: context)
        XCTAssertEqual(logbook.nameToShow(for: olivia, in: context), "Olivia")
    }

    func testControlsSayWhichTwin() {
        var state = ControlState()
        state.hasBaby = true
        state.name = "Olivia"
        state.unit = .ounces
        state.lastBottleML = 4 * VolumeUnit.millilitersPerOunce
        state.suggestedSide = .left
        XCTAssertEqual(state.bottleValue, "Olivia · 4 oz")
        XCTAssertEqual(state.sleepValue, "Olivia · Awake")
        XCTAssertEqual(state.nursingValue, "Olivia · Start on the left")
    }

    // MARK: The side

    func testSuggestsNoSideWhenNobodyKnowsTheLastOne() {
        defer { Prefs.lastNursingSide = nil }
        func value() -> String {
            var state = ControlState()
            state.hasBaby = true
            return state.nursingValue
        }
        Prefs.lastNursingSide = nil
        XCTAssertEqual(value(), "Start nursing")
        Prefs.lastNursingSide = .right
        XCTAssertEqual(value(), "Start on the left")
        Prefs.lastNursingSide = .left
        XCTAssertEqual(value(), "Start on the right")
    }

    // MARK: A tap that wasn't saved

    func testSaysATapWasNotSavedForAFewMinutes() {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        XCTAssertNil(WidgetTap.problem(at: now))
        WidgetTap.save(now: now) { throw LogbookError.viewOnly }
        XCTAssertEqual(WidgetTap.problem(at: now)?.text, "Not saved. You can only view this log.")
        XCTAssertEqual(WidgetTap.problem(at: now)?.until, now.addingTimeInterval(WidgetTap.shownFor))
        XCTAssertNil(WidgetTap.problem(at: now.addingTimeInterval(WidgetTap.shownFor)))
        WidgetTap.save(now: now) { throw Full() }
        XCTAssertEqual(WidgetTap.problem(at: now)?.text, "Not saved. Open Mina.")
    }

    func testTheNextTapThatIsSavedTakesTheWarningAway() throws {
        logFromWidget(EntryDraft(kind: .bottle, startedAt: .now), logbook: logbook)
        XCTAssertNotNil(WidgetTap.problem(at: .now), "there is no baby to log for")
        let baby = try logbook.createBaby(name: "Olivia", birthDate: .now, in: context)
        logFromWidget(EntryDraft(kind: .bottle, startedAt: .now), logbook: logbook)
        XCTAssertNil(WidgetTap.problem(at: .now))
        XCTAssertNotNil(logbook.lastFeed(for: baby, in: context))
    }

    func testTheWidgetRedrawsWhenTheWarningRunsOut() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        let now = calendar.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 9))!
        let until = now.addingTimeInterval(WidgetTap.shownFor)
        let dates = WidgetTimeline.dates(from: now, also: until, calendar: calendar)
        XCTAssertEqual(dates[1], until)
        XCTAssertEqual(dates.count, 10)
        XCTAssertEqual(WidgetTimeline.dates(from: now, also: now.addingTimeInterval(-60), calendar: calendar).count, 9)
    }
}
