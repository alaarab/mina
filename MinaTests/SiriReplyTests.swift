import CoreData
import XCTest
@testable import Mina

/// What Siri answers, and that it matches what is in the log.
final class SiriReplyTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Olivia", birthDate: now, in: context)
    }
    override func tearDown() { baby = nil; logbook = nil; Prefs.lastNursingSide = nil; SpokenStop.remember(at: .distantPast) }

    // MARK: Which baby

    func testALogThatIsNotOpenYetIsNotABabyThatWasNeverSetUp() {
        let olivia = UUID(), emma = UUID()
        XCTAssertThrowsError(try BabyChoice.pick(nil, from: [], selected: nil, logOpened: false)) { XCTAssertTrue($0 is LogNotOpenError) }
        // Only the other log opened: this must not go into that one.
        XCTAssertThrowsError(try BabyChoice.pick(nil, from: [emma], selected: olivia, logOpened: false)) { XCTAssertTrue($0 is LogNotOpenError) }
        XCTAssertThrowsError(try BabyChoice.pick(olivia, from: [emma], selected: nil, logOpened: false)) { XCTAssertTrue($0 is LogNotOpenError) }
        XCTAssertEqual(try BabyChoice.pick(nil, from: [emma], selected: emma, logOpened: false), emma)
        XCTAssertNil(try BabyChoice.pick(nil, from: [emma], selected: nil, logOpened: false))
    }

    func testAsksWhichTwinUnlessOneIsNamedOrSelected() {
        let olivia = UUID(), emma = UUID(), gone = UUID()
        XCTAssertNil(try BabyChoice.pick(nil, from: [], selected: nil, logOpened: true), "Logbook says to set up")
        XCTAssertNil(try BabyChoice.pick(nil, from: [olivia], selected: gone, logOpened: true))
        XCTAssertEqual(try BabyChoice.pick(emma, from: [olivia, emma], selected: olivia, logOpened: true), emma)
        XCTAssertEqual(try BabyChoice.pick(nil, from: [olivia, emma], selected: olivia, logOpened: true), olivia)
        for selected in [nil, gone] {
            XCTAssertThrowsError(try BabyChoice.pick(nil, from: [olivia, emma], selected: selected, logOpened: true)) {
                guard case LogbookError.ambiguous = $0 else { return XCTFail("\($0)") }
            }
        }
    }

    /// Whoever kept their own log after joining the partner's. No name tells
    /// the two apart, so every phrase was turned down.
    @MainActor
    func testOneBabyWithTwoLogsIsNotAskedAbout() async throws {
        let picked = Prefs.selectedBabyID
        defer { Prefs.selectedBabyID = picked }
        Prefs.selectedBabyID = nil
        let copy = try logbook.createBaby(name: "olivia", birthDate: now, in: context)
        let shown = try XCTUnwrap(logbook.currentBaby(in: context))
        let used = try await logbook.perform { _, baby in baby.objectID }
        XCTAssertEqual(used, shown.objectID)
        XCTAssertEqual(BabyQuery.one(ofEach: [baby, copy], persistence: logbook.persistence).count, 2, "two of one name in one log are two babies")
        XCTAssertEqual(BabyQuery.one(ofEach: [], persistence: logbook.persistence), [])

        try logbook.createBaby(name: "Emma", birthDate: now, in: context)
        do { _ = try await logbook.perform { _, baby in baby.objectID }; XCTFail("a twin is") } catch LogbookError.ambiguous {}
    }

    // MARK: Undo

    /// "Mina woke up" makes no entry, and Undo took out the bottle before it.
    func testUndoAfterAStoppedTimerLeavesTheEntryBeforeItAlone() throws {
        let start = Date.now
        XCTAssertFalse(SpokenStop.wasLast(in: context))
        XCTAssertEqual(try EndSleepIntent.wake(baby, in: context, logbook: logbook), "Olivia wasn't marked as asleep, so nothing was saved. You can add the sleep in Mina.")
        XCTAssertFalse(SpokenStop.wasLast(in: context), "nothing was ended")

        try logbook.startSleep(for: baby, at: start.addingTimeInterval(-3_600), in: context)
        try logbook.add(EntryDraft(kind: .bottle, startedAt: start), to: baby, in: context)
        _ = try EndSleepIntent.wake(baby, in: context, logbook: logbook)
        XCTAssertTrue(SpokenStop.wasLast(in: context))
        XCTAssertFalse(SpokenStop.wasLast(in: context, now: .now.addingTimeInterval(20 * 60)), "too long ago to undo anything")

        try logbook.add(EntryDraft(kind: .diaper), to: baby, in: context)
        XCTAssertFalse(SpokenStop.wasLast(in: context), "the diaper can be undone")

        try logbook.startNursing(side: .left, for: baby, at: start.addingTimeInterval(-600), in: context)
        _ = try LogNursingIntent.record(side: .left, minutes: nil, for: baby, in: context, logbook: logbook)
        XCTAssertTrue(SpokenStop.wasLast(in: context))
    }

    // MARK: Replies

    func testAStoppedTimerSaysTheSideThatWasSaved() throws {
        try logbook.startNursing(side: .left, for: baby, at: now.addingTimeInterval(-14 * 60), in: context)
        let (entry, stopped) = try LogNursingIntent.record(side: .right, minutes: nil, for: baby, in: context, logbook: logbook, now: now)
        XCTAssertTrue(stopped)
        XCTAssertEqual(logbook.lastFeed(for: baby, in: context)?.side, .left)
        XCTAssertEqual(LogNursingIntent.stopped(entry), "Stopped Olivia's nursing timer at 14 minutes, on the left.")
    }

    func testUndoDoesNotReadOutWhatWasTyped() throws {
        var note = EntryDraft(kind: .note, startedAt: now)
        note.note = "Called the doctor about the rash"
        XCTAssertEqual(UndoLastEntryIntent.removed(EntrySnapshot(entry: try logbook.add(note, to: baby, in: context))), "Removed the note for Olivia.")
        var medicine = EntryDraft(kind: .medicine, startedAt: now)
        medicine.label = "Vitamin D"
        XCTAssertEqual(UndoLastEntryIntent.removed(EntrySnapshot(entry: try logbook.add(medicine, to: baby, in: context))), "Removed the medicine for Olivia.")
        var diaper = EntryDraft(kind: .diaper, startedAt: now)
        diaper.diaper = .wet
        XCTAssertEqual(UndoLastEntryIntent.removed(EntrySnapshot(entry: try logbook.add(diaper, to: baby, in: context))), "Removed the wet diaper for Olivia.")
    }

    func testCountsTodaysDiapersBeforeTheFirstFeed() throws {
        XCTAssertEqual(SpokenStatus(name: "Olivia", now: now).lastMealAndToday, "No feeds logged for Olivia yet.")
        var diaper = EntryDraft(kind: .diaper, startedAt: now)
        diaper.diaper = .wet
        let entry = try logbook.add(diaper, to: baby, in: context)
        XCTAssertEqual(SpokenStatus(now: now, summary: DaySummary(entries: [entry], day: now, now: now)).today, "Today: no feeds logged, 1 wet and 0 dirty diaper.")
    }
}
