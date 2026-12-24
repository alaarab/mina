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

    // MARK: Two phones, one nap

    @discardableResult
    private func sleep(from: Double, to: Double? = nil) throws -> LogEntry {
        var draft = EntryDraft(kind: .sleep, startedAt: after(from))
        draft.endedAt = to.map(after)
        return try logbook.add(draft, to: baby, in: context)
    }

    private func minutes(_ entry: LogEntry) throws -> Double {
        try XCTUnwrap(entry.endedAt).timeIntervalSince(try XCTUnwrap(entry.startedAt)) / 60
    }

    /// Both parents tapped Sleep before their phones synced. One "Woke up"
    /// ends the nap, and the two entries add up to it.
    func testWakingEndsTheSleepBothPhonesStarted() throws {
        let mom = try sleep(from: 0)
        let dad = try sleep(from: 5)
        XCTAssertEqual(logbook.ongoingSleep(for: baby, in: context), dad)
        XCTAssertEqual(try logbook.endSleep(for: baby, at: after(60), in: context), dad)
        XCTAssertEqual(try minutes(dad), 55)
        XCTAssertEqual(try minutes(mom), 5)
        XCTAssertNil(logbook.ongoingSleep(for: baby, in: context))
        XCTAssertNil(try logbook.endSleep(for: baby, at: after(61), in: context))
    }

    /// Today logs on the minute, so two phones can write the very same start.
    func testTheSameStartOnBothPhonesCountsOnce() throws {
        let entries = [try sleep(from: 0), try sleep(from: 0)]
        XCTAssertNotNil(try logbook.endSleep(for: baby, at: after(60), in: context))
        XCTAssertEqual(try entries.map(minutes).sorted(), [0, 60])
        XCTAssertNil(logbook.ongoingSleep(for: baby, in: context))
    }

    func testStoppingATimerRunsTheAfterSaveHooks() throws {
        let previous = Logbook.anyEntryLogged
        defer { Logbook.anyEntryLogged = previous }
        var refreshes = 0
        try sleep(from: 0)
        let nursing = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        Logbook.anyEntryLogged = { _, _ in refreshes += 1 }
        try logbook.endSleep(for: baby, at: after(30), in: context)
        XCTAssertEqual(refreshes, 1, "the Watch and the digest hear that she woke up")
        try logbook.endNursing(nursing, at: after(30), in: context)
        XCTAssertEqual(refreshes, 2)
    }

    func testALeftoverBehindAFinishedSleepIsNotAsleep() throws {
        let mom = try sleep(from: 0)
        try sleep(from: 5, to: 60)
        XCTAssertNil(logbook.ongoingSleep(for: baby, in: context), "the partner already ended this nap")
        XCTAssertNil(try logbook.endSleep(for: baby, at: after(70), in: context), "a toggle must start a new sleep here, not stop at the leftover")
        XCTAssertEqual(try minutes(mom), 5)
    }

    func testForgottenSleepsNeverBecomeDaysLong() throws {
        let forgotten = try sleep(from: 0)
        let next = try sleep(from: 3 * 24 * 60)
        try logbook.endSleep(for: baby, at: after(3 * 24 * 60 + 90), in: context)
        XCTAssertEqual(try minutes(next), 90)
        XCTAssertEqual(try minutes(forgotten), 0, "nobody knows how long, so nothing is counted")

        let last = try sleep(from: 10 * 24 * 60)
        XCTAssertEqual(try logbook.endSleep(for: baby, at: after(12 * 24 * 60), in: context), last)
        XCTAssertEqual(try minutes(last), 0)
    }

    // MARK: Nursing timers nobody stopped

    func testEndingNursingClosesTheOtherPhonesTimer() throws {
        let mom = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        var draft = EntryDraft(kind: .nursing, startedAt: after(3))
        draft.side = .right
        draft.label = "right:\(Int(after(3).timeIntervalSince1970))"
        let dad = try logbook.add(draft, to: baby, in: context)
        try logbook.endNursing(dad, at: after(20), in: context)
        XCTAssertEqual(dad.label, "right 17m")
        XCTAssertEqual(mom.label, "left 3m")
        XCTAssertEqual(mom.endedAt, after(3))
        XCTAssertEqual(Prefs.lastNursingSide, .right)
        XCTAssertNil(logbook.ongoingNursing(for: baby, in: context))
    }

    /// A timer left on days ago is off Today but was still "running", so
    /// tapping Nurse handed it back and the new feed was never logged.
    func testAForgottenTimerDoesNotSwallowTheNextFeed() throws {
        let old = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        try logbook.switchNursingSide(old, at: after(10), in: context)
        let days = 3.0 * 24 * 60
        let new = try logbook.startNursing(side: .left, for: baby, at: after(days), in: context)
        XCTAssertNotEqual(new, old)
        XCTAssertEqual(logbook.ongoingNursing(for: baby, in: context), new)
        XCTAssertEqual(old.endedAt, after(10), "it ran at least until the last switch")
        XCTAssertEqual(old.label, "left 10m · right <1m")
        XCTAssertEqual(try logbook.startNursing(side: .right, for: baby, at: after(days + 1), in: context), new)
    }

    /// "Mina nursed on the left" records a session that is over.
    func testNursingWithNoLengthIsNotATimer() throws {
        var draft = EntryDraft(kind: .nursing, startedAt: start)
        draft.side = .left
        let spoken = try logbook.add(draft, to: baby, in: context)
        XCTAssertEqual(spoken.endedAt, start)
        XCTAssertEqual(spoken.title(unit: .ounces, now: after(600)), "Nursed · left")
        XCTAssertNil(logbook.ongoingNursing(for: baby, in: context))

        // The released build left these open; they close as soon as a timer does.
        spoken.endedAt = nil
        try context.save()
        XCTAssertNil(logbook.ongoingNursing(for: baby, in: context))
        let timer = try logbook.startNursing(side: .right, for: baby, at: after(90), in: context)
        try logbook.endNursing(timer, at: after(100), in: context)
        XCTAssertEqual(spoken.endedAt, start)
        XCTAssertEqual(timer.label, "right 10m")
    }
}
