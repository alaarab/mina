import CoreData
import XCTest
@testable import Mina

/// Both parents time one feed, Kim's timer is the later one and Kim stops it. The
/// one on this phone is over then too, but its Live Activity can still stand there
/// until Mina runs again, with buttons.
final class LeftoverTimerTapTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var ours: LogEntry!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
        ours = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
    }
    override func tearDown() {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks
        (ours, baby, logbook) = (nil, nil, nil)
    }

    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    /// Kim's, from minute 2.
    private func kims(until end: Date?) throws -> LogEntry {
        var draft = EntryDraft(kind: .nursing, startedAt: at(2))
        draft.side = .left
        draft.endedAt = end
        draft.label = end == nil ? "left:\(Int(at(2).timeIntervalSince1970))" : "left 18m"
        let entry = try logbook.add(draft, to: baby, in: context)
        entry.deviceID = "kims-phone"
        try context.save()
        return entry
    }

    private func nursed() -> TimeInterval {
        DaySummary(entries: logbook.entries(for: baby, from: .distantPast, in: context), day: start, now: at(90)).nursingSeconds
    }

    func testDoneDoesNotAddTheHourSince() throws {
        _ = try kims(until: at(20))
        XCTAssertEqual(nursed(), 20 * 60)
        let answer = TimerTap.end(try XCTUnwrap(ours.id), logbook: logbook, now: at(80))
        XCTAssertEqual(answer.logged, "Nursing stopped · 2m", "until Kim's timer took over")
        XCTAssertEqual(ours.endedAt, at(2))
        XCTAssertEqual(nursed(), 20 * 60)
    }

    func testSwitchSideDoesNotEither() throws {
        _ = try kims(until: at(20))
        let answer = TimerTap.switchSide(try XCTUnwrap(ours.id), to: .right, logbook: logbook, now: at(80))
        XCTAssertEqual(answer.logged, "Nursing stopped · 2m")
        XCTAssertEqual(nursed(), 20 * 60)
    }

    /// The switch went to the timer nobody sees any more.
    func testSwitchSideIsForTheOneThatRuns() throws {
        let theirs = try kims(until: nil)
        let id = try XCTUnwrap(ours.id)
        XCTAssertNil(TimerTap.switchSide(id, to: .right, logbook: logbook, now: at(8)).logged)
        XCTAssertEqual(ControlState.currentSide(of: theirs), .right)
        XCTAssertEqual(Logbook.sideLog(of: ours).count, 1)
        _ = TimerTap.switchSide(id, to: .right, logbook: logbook, now: at(8.02))
        XCTAssertEqual(ControlState.currentSide(of: theirs), .right, "a double tap")
        XCTAssertEqual(TimerTap.end(id, logbook: logbook, now: at(14)).logged, "Nursing stopped · 12m")
        XCTAssertEqual(theirs.label, "left 6m · right 6m")
        XCTAssertEqual(nursed(), 14 * 60)
    }
}
