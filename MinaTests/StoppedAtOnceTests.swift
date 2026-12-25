import CoreData
import XCTest
@testable import Mina

/// "Nurse" tapped by mistake and "Done" right after. It is in the log as a feed, the
/// alarm goes by it, and "Undo" sets the timer running again.
final class StoppedAtOnceTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: start.addingTimeInterval(-20 * 86_400), in: context)
    }
    override func tearDown() { (baby, logbook) = (nil, nil) }

    private func done(after seconds: TimeInterval, hasAlarm: Bool = false) throws -> (entry: LogEntry, offer: UndoOffer) {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context), now = start.addingTimeInterval(seconds)
        var stopped = StoppedTimers(.nursing, for: baby, in: context)
        try logbook.endNursing(entry, at: now, in: context)
        stopped.noteEnds()
        return (entry, .nursingStopped(entry, hasAlarm: hasAlarm, now: now) { [stopped] in try self.logbook.resume(stopped, for: self.baby, in: self.context) })
    }

    private func feeds() -> [LogEntry] { logbook.entries(for: baby, from: .distantPast, in: context) }

    func testTodaySaysThatItCountsAndTakesItOut() throws {
        let (_, offer) = try done(after: 20)
        XCTAssertEqual(offer.message, "Nursing stopped · <1m. It counts as a feed.")
        XCTAssertTrue(offer.spoken.hasSuffix("Not a feed and Undo are at the bottom of the screen."), offer.spoken)
        try logbook.takeBack(try XCTUnwrap(offer.notAFeed), in: context)
        XCTAssertEqual(feeds(), [])
    }

    func testAndThatTheAlarmMoved() throws {
        XCTAssertEqual(try done(after: 20, hasAlarm: true).offer.message, "Nursing stopped · <1m. It counts as a feed and moved the alarm.")
    }

    /// For a slip on "Done" while she is on.
    func testUndoStillSetsTheTimerRunning() throws {
        let (entry, offer) = try done(after: 20)
        XCTAssertNil(offer.run())
        XCTAssertNil(entry.endedAt)
        XCTAssertTrue(entry.isOngoingNursing)
    }

    /// A failed Undo comes back with both.
    func testAFailedUndoOffersBothAgain() throws {
        struct DiskFull: Error {}
        var (_, offer) = try done(after: 20)
        let logged = offer.notAFeed
        offer = UndoOffer(message: "Stopped") { throw DiskFull() }
        offer.notAFeed = logged
        XCTAssertNotNil(offer.run()?.again?.notAFeed)
    }

    func testOtherFeedsAreAsBefore() throws {
        let (_, offer) = try done(after: 60)
        XCTAssertEqual(offer.message, "Nursing stopped · 1m")
        XCTAssertNil(offer.notAFeed)
        XCTAssertTrue(offer.spoken.hasSuffix("Edit and Undo are at the bottom of the screen."))
    }

    /// Left on for a day, it ends where she last changed sides, here at its start.
    /// That was a feed.
    func testAForgottenTimerIsNotAMistake() throws {
        let (entry, offer) = try done(after: Logbook.forgottenAfter + 3600)
        XCTAssertEqual(entry.duration(), 0)
        XCTAssertNil(offer.notAFeed)
        XCTAssertEqual(offer.message, "Nursing stopped · <1m")
    }

    func testTheLockScreenSaysSo() throws {
        let id = try XCTUnwrap(logbook.startNursing(side: .left, for: baby, at: start, in: context).id)
        let answer = TimerTap.end(id, logbook: logbook, now: start.addingTimeInterval(20))
        XCTAssertEqual(answer.logged, "Nursing stopped · <1m")
        XCTAssertEqual(answer.detail, "Counts as a feed. If not, delete it in Mina.")
        let other = try XCTUnwrap(logbook.startNursing(side: .left, for: baby, at: start.addingTimeInterval(3600), in: context).id)
        XCTAssertEqual(TimerTap.end(other, logbook: logbook, now: start.addingTimeInterval(3600 + 300)).detail, "left 5m")
    }
}
