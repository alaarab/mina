import CoreData
import XCTest
@testable import Mina

/// What Today makes of its entries has to match what the widgets, the Watch
/// and the calendar say about the same log.
final class TodayLogTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Test", birthDate: start, in: context)
    }

    private func after(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    @discardableResult
    private func log(_ kind: EntryKind, from: Date, to: Date? = nil, label: String = "") throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: from)
        draft.endedAt = to
        draft.label = label
        return try logbook.add(draft, to: baby, in: context)
    }

    private var shown: [LogEntry] { logbook.entries(for: baby, from: .distantPast, in: context) }

    // MARK: Running timers

    func testTodayAgreesWithTheWidgetsOnWhoIsAsleep() throws {
        XCTAssertNil(TodayLog.running(.sleep, in: shown))
        let mom = try log(.sleep, from: start)
        XCTAssertEqual(TodayLog.running(.sleep, in: shown), mom)

        // Dad's phone timed the same nap and has already ended it.
        let dad = try log(.sleep, from: after(5), to: after(60))
        XCTAssertNil(TodayLog.running(.sleep, in: shown))
        XCTAssertNil(logbook.ongoingSleep(for: baby, in: context))
        dad.startedAt = start
        try context.save()
        XCTAssertNil(TodayLog.running(.sleep, in: shown), "the same start on both phones")
        XCTAssertNil(logbook.ongoingSleep(for: baby, in: context))
    }

    func testNursingWithoutASideLogIsNotATimer() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        XCTAssertEqual(TodayLog.running(.nursing, in: shown), entry)
        entry.label = nil       // "Mina nursed on the left", from a phone on 1.1.1
        try context.save()
        XCTAssertNil(TodayLog.running(.nursing, in: shown))
        XCTAssertNil(logbook.ongoingNursing(for: baby, in: context))
    }

    func testOnlyTheLatestSleepCanStillBeGoing() throws {
        let nap = try log(.sleep, from: start, to: after(60))
        XCTAssertTrue(logbook.canStillBeAsleep(nap, now: after(90)), "ended by mistake")
        XCTAssertFalse(logbook.canStillBeAsleep(nap, now: after(25 * 60)))
        let next = try log(.sleep, from: after(120), to: after(150))
        XCTAssertFalse(logbook.canStillBeAsleep(nap, now: after(160)))
        XCTAssertTrue(logbook.canStillBeAsleep(next, now: after(160)))
        XCTAssertFalse(logbook.canStillBeAsleep(try log(.bath, from: after(155)), now: after(160)))
    }
}
