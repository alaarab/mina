import CoreData
import XCTest
@testable import Mina

/// The phone's date was set ahead, by hand or for a game, and is right again.
/// What was logged meanwhile is dated in the future.
final class UndoAfterWrongClockTests: XCTestCase {
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private let now = Date(timeIntervalSince1970: Date.now.timeIntervalSince1970.rounded())
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var ada: Baby!

    override func setUpWithError() throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        ada = try logbook.createBaby(name: "Ada", birthDate: now - 86_400 * 30, in: context)
        Prefs.defaults.removeObject(forKey: "siri.stoppedTimer")
    }

    override func tearDown() {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks
        Prefs.defaults.removeObject(forKey: "siri.stoppedTimer")
    }

    @discardableResult
    private func log(_ kind: EntryKind, _ seconds: TimeInterval, for baby: Baby? = nil) throws -> LogEntry {
        let entry = try logbook.add(EntryDraft(kind: kind, startedAt: now + seconds), to: baby ?? ada, in: context)
        entry.createdAt = now + seconds
        try Logbook.commit(context)
        return entry
    }

    func testUndoTakesTheLastEntryAndNotOneFromTheFuture() throws {
        let bottle = try log(.bottle, 86_400)
        try log(.diaper, -60)
        XCTAssertEqual(try logbook.undoLastEntry(for: ada, now: now, in: context)?.kind, .diaper)
        XCTAssertNil(try logbook.undoLastEntry(for: ada, now: now, in: context))
        XCTAssertEqual(logbook.entries(for: ada, from: .distantPast, in: context), [bottle])
    }

    func testUndoIsForTheTwinLoggedLast() throws {
        let bea = try logbook.createBaby(name: "Bea", birthDate: now - 86_400 * 30, in: context)
        try log(.bottle, 86_400, for: bea)
        try log(.bottle, -60)
        XCTAssertEqual(UndoLastEntryIntent.lastLoggedBabyID(in: context), ada.id)
    }

    /// Or the bottle before the nap goes, which was real.
    func testATimerThatEndedLastIsStillKnown() throws {
        try log(.bottle, 86_400)
        try log(.bottle, -120)
        SpokenStop.remember(at: now - 60)
        XCTAssertTrue(SpokenStop.wasLast(in: context, now: now))
        try log(.diaper, -30)
        XCTAssertFalse(SpokenStop.wasLast(in: context, now: now))
    }
}
