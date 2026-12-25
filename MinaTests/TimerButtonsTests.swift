import AppIntents
import CoreData
import XCTest
@testable import Mina

/// The buttons on the Live Activities for nursing and sleep. Until now a nursing
/// session took unlocking the phone and opening Mina to switch sides.
final class TimerButtonsTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private let hooks = (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged)
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = (nil, nil, nil)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: start, in: context)
    }
    override func tearDown() {
        (Logbook.feedLogged, Logbook.anyEntryLogged, Logbook.timerChanged) = hooks
        (baby, logbook) = (nil, nil)
    }

    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }
    private func nurse(_ side: NursingSide = .left) throws -> (LogEntry, UUID) {
        let entry = try logbook.startNursing(side: side, for: baby, at: start, in: context)
        return (entry, try XCTUnwrap(entry.id))
    }
    private func sleep(at date: Date, phone: String? = nil) throws -> (LogEntry, UUID) {
        let entry = try logbook.add(EntryDraft(kind: .sleep, startedAt: date), to: baby, in: context)
        if let phone { entry.deviceID = phone }
        return (entry, try XCTUnwrap(entry.id))
    }
    private func state(_ entry: LogEntry) throws -> CareTimerAttributes.ContentState {
        let timer = try XCTUnwrap(TimerSnapshot(entry))
        return .init(startedAt: timer.startedAt, detail: timer.detail)
    }

    // MARK: Nursing

    func testSwitchingAsksForTheSideItShowedSoASecondTapChangesNothing() throws {
        let (entry, id) = try nurse()
        let asked = try state(entry).nextSide
        XCTAssertEqual(asked, .right)
        XCTAssertEqual(TimerTap.switchSide(id, to: asked, logbook: logbook, now: at(8)), .init(at: at(8)))
        XCTAssertEqual(TimerTap.switchSide(id, to: asked, logbook: logbook, now: at(8.02)), .init(at: at(8.02)))
        XCTAssertEqual(ControlState.currentSide(of: entry), .right)
        XCTAssertEqual(Logbook.sideLog(of: entry).count, 2)
        XCTAssertEqual(try state(entry).nextSide, .left)
        _ = TimerTap.switchSide(id, to: .left, logbook: logbook, now: at(12))
        XCTAssertEqual(ControlState.currentSide(of: entry), .left)
    }

    func testDoneLogsWhatTodaysDoneWould() throws {
        let (entry, id) = try nurse()
        _ = TimerTap.switchSide(id, to: .right, logbook: logbook, now: at(8))
        let answer = TimerTap.end(id, logbook: logbook, now: at(14))
        XCTAssertEqual(answer, .init(logged: "Nursing stopped · 14m", detail: "left 8m · right 6m", at: at(14)))
        XCTAssertEqual(entry.endedAt, at(14))
        // The second half of a double tap, and one on "Switch side" that comes too late.
        XCTAssertEqual(TimerTap.end(id, logbook: logbook, now: at(14.02)).logged, "Nursing stopped · 14m")
        XCTAssertEqual(TimerTap.switchSide(id, to: .left, logbook: logbook, now: at(15)).logged, "Nursing stopped · 14m")
        XCTAssertEqual(entry.endedAt, at(14))
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 1)
    }

    func testOneTheOtherPhoneHasEndedKeepsItsEnd() throws {
        let (entry, id) = try nurse()
        try logbook.endNursing(entry, at: at(10), in: context)
        XCTAssertEqual(TimerTap.end(id, logbook: logbook, now: at(30)).logged, "Nursing stopped · 10m")
        XCTAssertEqual(entry.endedAt, at(10))
        // Nor does it end the next feed, timed there since.
        let next = try logbook.startNursing(side: .right, for: baby, at: at(25), in: context)
        _ = TimerTap.end(id, logbook: logbook, now: at(31))
        XCTAssertNil(next.endedAt)
    }

    /// Both phones have one going, and Mina shows the later.
    func testDoneLeavesNoTimerRunningOnEitherPhone() throws {
        let (entry, id) = try nurse()
        var draft = EntryDraft(kind: .nursing, startedAt: at(2))
        draft.side = .right
        draft.label = "right:\(Int(at(2).timeIntervalSince1970))"
        let other = try logbook.add(draft, to: baby, in: context)
        XCTAssertEqual(TimerTap.end(id, logbook: logbook, now: at(12)).logged, "Nursing stopped · 10m")
        XCTAssertEqual(other.endedAt, at(12))
        XCTAssertNotNil(entry.endedAt)
    }

    // MARK: Sleep

    func testWokeUpEndsTheSleepOnce() throws {
        let (entry, id) = try sleep(at: start)
        let answer = TimerTap.end(id, logbook: logbook, now: at(80))
        XCTAssertEqual(answer.logged, "Woke up · slept 1h 20m")
        XCTAssertEqual(answer.detail, "\(Format.time(start)) to \(Format.time(at(80)))")
        XCTAssertEqual(TimerTap.end(id, logbook: logbook, now: at(81)), .init(logged: answer.logged, detail: answer.detail, at: at(81)))
        XCTAssertEqual(entry.endedAt, at(80))
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 1)
    }

    /// The other parent ended this nap and put her down again, and this phone
    /// still shows the first. She is awake now all the same.
    func testWokeUpIsAboutHerNotAboutTheOlderNap() throws {
        let (entry, id) = try sleep(at: start)
        try logbook.endSleep(for: baby, at: at(40), in: context)
        let (later, _) = try sleep(at: at(60), phone: "kims-phone")
        XCTAssertEqual(TimerTap.end(id, logbook: logbook, now: at(90)).logged, "Woke up · slept 30m")
        XCTAssertEqual(later.endedAt, at(90))
        XCTAssertEqual(entry.endedAt, at(40))
    }

    func testATimerThatWasDeletedSaysSo() throws {
        let (entry, id) = try nurse()
        try logbook.delete(entry, in: context)
        for answer in [TimerTap.end(id, logbook: logbook), TimerTap.switchSide(id, to: .right, logbook: logbook)] {
            XCTAssertEqual(answer.logged, "This timer was deleted")
        }
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 0)
    }

    func testWhyItWasNotSavedInTheWidgetsWords() {
        XCTAssertEqual(WidgetTap.words(for: LogbookError.viewOnly), "Not saved. You can only view this log.")
        XCTAssertEqual(WidgetTap.words(for: LogbookError.notSetUp), "Not saved. Open Mina.")
    }

    // MARK: What the activity shows next

    func testWhatBecomesOfTheActivity() throws {
        let (entry, _) = try nurse()
        let timer = try XCTUnwrap(TimerSnapshot(entry)), shown = try state(entry)
        func next(isOver: Bool = false, running: Bool, _ answer: TimerTap.Answer?, _ minutes: Double = 0) -> CareTimerPolicy.Next {
            CareTimerPolicy.next(for: shown, isOver: isOver, running: running ? timer : nil, answer: answer, now: at(minutes))
        }
        XCTAssertEqual(next(running: true, nil), .show(shown))
        XCTAssertEqual(next(running: false, nil), .end(nil), "ended in Mina, or on the other phone")

        var failed = shown
        failed.problem = "Not saved. Open Mina."
        let problem = TimerTap.Answer(problem: failed.problem, at: start)
        XCTAssertEqual(next(running: true, problem, 0.5), .show(failed))
        XCTAssertEqual(next(running: true, problem, 1), .show(shown), "the words go again")

        var done = TimerTap.Answer(logged: "Nursing stopped · 14m", detail: "left 8m · right 6m", at: start)
        let last = CareTimerAttributes.ContentState(startedAt: start, detail: done.detail, logged: done.logged)
        XCTAssertEqual(next(running: false, done), .show(last), "the Dynamic Island would drop it")
        done.isRead = true
        XCTAssertEqual(next(running: false, done, 0.1), .end(last))
        XCTAssertEqual(next(isOver: true, running: false, done, 0.2), .leave, "another save must not take the words away")
        XCTAssertEqual(next(running: true, done, 0.2), .show(shown), "Undo in Mina")
        XCTAssertEqual(next(isOver: true, running: true, done, 0.2), .end(nil), "that one can't run on")
        XCTAssertEqual(next(running: false, done, 5), .end(nil), "ended again later, in Mina")
    }

    /// Put up by the version before, and still there after the update.
    func testAnActivityFromBeforeTheUpdateIsStillReadable() throws {
        let old = Data(#"{"startedAt":801692800,"detail":"Left"}"#.utf8)
        let state = try JSONDecoder().decode(CareTimerAttributes.ContentState.self, from: old)
        XCTAssertEqual(state, .init(startedAt: Date(timeIntervalSinceReferenceDate: 801_692_800), detail: "Left"))
        XCTAssertEqual(state.nextSide, .right)
        XCTAssertNil(CareTimerAttributes.ContentState(startedAt: start, detail: "Sleeping").nextSide)
    }

    func testTheButtonsStayOutOfShortcutsAndCarryTheirTimer() throws {
        let id = UUID()
        XCTAssertFalse(TimerSwitchSideIntent.isDiscoverable)
        XCTAssertFalse(TimerEndIntent.isDiscoverable)
        let change = TimerSwitchSideIntent(timer: id, to: .right)
        XCTAssertEqual([change.timer, change.side], [id.uuidString, "right"])
        XCTAssertEqual(TimerEndIntent(timer: id).timer, id.uuidString)
    }
}
