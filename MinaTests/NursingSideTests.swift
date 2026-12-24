import CoreData
import XCTest
@testable import Mina

/// The side to start on: the other one from where the newest session finished,
/// whatever was typed last. The widget button starts on it without asking.
final class NursingSideTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private let finishesKey = "nursingFinishes"

    override func setUpWithError() throws {
        forget()
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        baby = try logbook.createBaby(name: "Test", birthDate: start, in: context)
    }
    override func tearDown() { forget() }

    private func forget() {
        Prefs.lastNursingSide = nil
        Prefs.defaults.removeObject(forKey: finishesKey)
    }

    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    /// "Already done", or a session from the partner's phone.
    @discardableResult
    private func session(_ side: NursingSide, from: Double, minutes: Double = 15) throws -> LogEntry {
        var draft = EntryDraft(kind: .nursing, startedAt: at(from))
        draft.side = side
        draft.endedAt = at(from + minutes)
        return try logbook.add(draft, to: baby, in: context)
    }

    /// A timer that changed sides every ten minutes.
    @discardableResult
    private func timed(_ sides: [NursingSide], from: Double) throws -> LogEntry {
        let timer = try logbook.startNursing(side: sides[0], for: baby, at: at(from), in: context)
        for index in sides.indices.dropFirst() { try logbook.switchNursingSide(timer, at: at(from + Double(index) * 10), in: context) }
        return try logbook.endNursing(timer, at: at(from + Double(sides.count) * 10), in: context)
    }

    func testAddingAnEarlierSessionKeepsTheSuggestedSide() throws {
        try timed([.right], from: 300)
        XCTAssertEqual(Prefs.suggestedNursingSide, .left)
        try session(.left, from: 0)
        XCTAssertEqual(Prefs.suggestedNursingSide, .left, "she last finished on the right")
    }

    func testCorrectingTheSideOfTheLastSessionMovesTheSuggestion() throws {
        let entry = try session(.left, from: 0)
        var edit = EntryDraft(entry: entry)
        edit.side = .right
        try logbook.update(entry, to: edit, in: context)
        XCTAssertEqual(Prefs.suggestedNursingSide, .left, "she finished on the right")
    }

    func testDeletingAMistakeForgetsItsSideAndUndoBringsItBack() throws {
        try session(.right, from: 0)
        let mistake = try timed([.left], from: 60)
        XCTAssertEqual(Prefs.suggestedNursingSide, .right)
        let deleted = DeletedEntry(mistake)
        try logbook.delete(mistake, in: context)
        XCTAssertEqual(Prefs.suggestedNursingSide, .left, "the last session left is on the right")
        try logbook.restore(deleted, to: baby, in: context)
        XCTAssertEqual(Prefs.suggestedNursingSide, .right)
    }

    func testStoppingAndUndoingGoesBackToTheSessionBefore() throws {
        try session(.right, from: 0)
        let now = Date.now
        let timer = try logbook.startNursing(side: .right, for: baby, at: now.addingTimeInterval(-900), in: context)
        try logbook.switchNursingSide(timer, at: now.addingTimeInterval(-300), in: context)
        XCTAssertEqual(Prefs.lastNursingSide, .right, "this one hasn't finished")
        let stopped = StoppedTimers(.nursing, for: baby, in: context)
        try logbook.endNursing(timer, at: now, in: context)
        XCTAssertEqual(Prefs.lastNursingSide, .left)
        try logbook.resume(stopped, for: baby, in: context)
        XCTAssertEqual(Prefs.lastNursingSide, .right)
    }

    /// Both sides, in either order: the split says where she finished.
    func testASwitchedSessionRemembersWhereItFinished() throws {
        let entry = try timed([.right, .left], from: 0)
        XCTAssertEqual(entry.label, "right 10m · left 10m")
        XCTAssertEqual(Prefs.suggestedNursingSide, .right)
        try session(.right, from: -100)
        XCTAssertEqual(Prefs.suggestedNursingSide, .right)
        XCTAssertEqual(try timed([.left, .right], from: 60).label, "left 10m · right 10m")
        XCTAssertEqual(Prefs.suggestedNursingSide, .left)
    }

    /// Correcting its length drops the split, and with it which side was last.
    func testCorrectingTheLengthOfASwitchedSessionKeepsItsLastSide() throws {
        try session(.right, from: -100)
        let entry = try timed([.right, .left], from: 0)
        var edit = EntryDraft(entry: entry)
        edit.endedAt = at(25)
        edit.label = ""
        try logbook.update(entry, to: edit, in: context)
        XCTAssertEqual(Prefs.lastNursingSide, .left)
        try logbook.add(EntryDraft(kind: .bath, startedAt: at(60)), to: baby, in: context)
        XCTAssertEqual(Prefs.lastNursingSide, .left)
    }

    /// Nothing says which side a "both" typed in by hand ended on.
    func testBothSidesLoggedByHandLeavesTheSuggestionAlone() throws {
        try session(.left, from: 0)
        try session(.both, from: 60)
        XCTAssertEqual(Prefs.suggestedNursingSide, .right)
    }

    /// 1.1.1 wrote every split left first and kept the side only in settings.
    func testTheSideKeptByTheReleasedVersionSurvivesTheUpdate() throws {
        let entry = try timed([.right, .left], from: 0)
        entry.label = "left 10m · right 10m"
        try context.save()
        Prefs.defaults.removeObject(forKey: finishesKey)
        try logbook.add(EntryDraft(kind: .bath, startedAt: at(30)), to: baby, in: context)
        XCTAssertEqual(Prefs.lastNursingSide, .left)
        try timed([.left, .right], from: 120)
        XCTAssertEqual(Prefs.lastNursingSide, .right)
    }

    /// The timer running through the update is the first to end after it.
    func testATimerThatRanThroughTheUpdate() throws {
        try session(.left, from: 0)
        let now = Date.now
        let timer = try logbook.startNursing(side: .left, for: baby, at: now.addingTimeInterval(-900), in: context)
        try logbook.switchNursingSide(timer, at: now.addingTimeInterval(-300), in: context)
        Prefs.defaults.removeObject(forKey: finishesKey)
        try logbook.endNursing(timer, at: now, in: context)
        XCTAssertEqual(Prefs.lastNursingSide, .right)
    }

    func testDeletingTheOnlySessionForgetsItsSide() throws {
        try session(.left, from: 0)
        XCTAssertEqual(Prefs.lastNursingSide, .left)
        try logbook.delete(try XCTUnwrap(logbook.lastFeed(for: baby, in: context)), in: context)
        XCTAssertNil(Prefs.lastNursingSide, "no sessions, no side")
    }

    // MARK: Timed on the other phone

    /// As the partner's phone saves it.
    private func theirs(_ split: String, from: Double) throws {
        let entry = try session(.both, from: from)
        entry.deviceID = "partner"
        entry.label = split
        try context.save()
        logbook.didChangeEntries(for: baby, in: context, feedChanged: false)
    }

    /// 1.1.1 writes the left one first however it went.
    func testASplitThatMayHaveEndedOnEitherSuggestsNothing() throws {
        try session(.left, from: -60)
        XCTAssertEqual(Prefs.lastNursingSide, .left)
        try theirs("left 9m · right 6m", from: 0)
        XCTAssertNil(Prefs.lastNursingSide, "nor the side from the session before")
        try theirs("right 9m · left 6m", from: 60)
        XCTAssertEqual(Prefs.lastNursingSide, .left, "only this version puts the right one first")
        try theirs("right 9m", from: 120)
        XCTAssertEqual(Prefs.lastNursingSide, .right)
    }

    /// The one before last ended here, so this phone still knows.
    func testDeletingTheNewestGoesBackToAnEarlierSwitchedSession() throws {
        let first = try timed([.left, .right], from: 0)
        let second = try timed([.right, .left], from: 60)
        XCTAssertEqual(first.label, "left 10m · right 10m")
        XCTAssertEqual(Prefs.lastNursingSide, .left)
        let deleted = DeletedEntry(first)
        try logbook.delete(second, in: context)
        XCTAssertEqual(Prefs.lastNursingSide, .right)
        try logbook.delete(first, in: context)
        XCTAssertNil(Prefs.lastNursingSide)
        try logbook.restore(deleted, to: baby, in: context)
        XCTAssertEqual(Prefs.lastNursingSide, .right)
    }

    /// Stopped here by mistake, set running again, and finished on the other phone.
    func testATimerSetRunningAgainForgetsWhereItHadStopped() throws {
        let now = Date.now
        let timer = try logbook.startNursing(side: .left, for: baby, at: now.addingTimeInterval(-1200), in: context)
        try logbook.switchNursingSide(timer, at: now.addingTimeInterval(-600), in: context)
        var stopped = StoppedTimers(.nursing, for: baby, in: context)
        try logbook.endNursing(timer, at: now, in: context)
        stopped.noteEnds()
        XCTAssertEqual(Prefs.lastNursingSide, .right)
        try logbook.resume(stopped, for: baby, in: context)
        timer.endedAt = now
        timer.label = "left 14m · right 6m"
        try context.save()
        logbook.didChangeEntries(for: baby, in: context, feedChanged: false)
        XCTAssertNil(Prefs.lastNursingSide)
    }
}
