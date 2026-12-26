import CoreData
import XCTest
@testable import Mina

/// The editor on an entry with no end that isn't a timer still going: "Mina
/// nursed" said to 1.1.1, or a timer another phone left open.
final class EditorOpenEntryTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        baby = try logbook.createBaby(name: "Test", birthDate: start, in: context)
    }
    override func tearDown() { Prefs.lastNursingSide = nil; Prefs.defaults.removeObject(forKey: "nursingFinishes") }

    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    /// 1.1.1 saved these with no end and no side log.
    private func nursedSaidTo111(_ side: NursingSide = .left) throws -> LogEntry {
        var draft = EntryDraft(kind: .nursing, startedAt: start)
        draft.side = side
        let entry = try logbook.add(draft, to: baby, in: context)
        entry.endedAt = nil
        entry.label = nil
        try context.save()
        return entry
    }

    /// What Save hands over for a session shown as finished.
    private func save(_ entry: LogEntry, from opened: EntryDraft, minutes: Double? = nil, _ change: (inout EntryDraft) -> Void = { _ in }) throws {
        var edited = opened
        change(&edited)
        let length = try minutes.map { $0 * 60 } ?? XCTUnwrap(opened.endedAt).timeIntervalSince(opened.startedAt)
        edited.endedAt = edited.startedAt.addingTimeInterval(length)
        if minutes != nil || edited.side != opened.side { edited.label = "" }
        try logbook.update(entry, from: opened, to: edited, stopNursingAt: edited.endedAt, in: context)
    }

    func testNursingWithNoLengthOpensAsOver() throws {
        let entry = try nursedSaidTo111()
        for hours in [1.0, 6, 30] {
            let (draft, isRunning) = EntryDraft.opening(entry, now: at(hours * 60))
            XCTAssertFalse(isRunning, "\(hours) hours on, it isn't “Still nursing”")
            XCTAssertEqual(draft.endedAt, start, "no length known, not the hours since")
        }
    }

    func testANoteOnItWritesOnlyTheNote() throws {
        let entry = try nursedSaidTo111()
        try save(entry, from: EntryDraft.opening(entry, now: at(360)).draft) { $0.note = "Sleepy" }
        XCTAssertEqual(entry.note, "Sleepy")
        XCTAssertEqual(entry.startedAt, start)
        XCTAssertEqual(entry.side, .left)
        XCTAssertNil(entry.label)
        XCTAssertEqual(entry.duration(now: at(360)), 0)
        XCTAssertEqual(entry.title(unit: .ounces, now: at(360)), "Nursed · left")
    }

    func testItsLengthStartAndSideCanBePutRight() throws {
        let entry = try nursedSaidTo111(.both)
        try save(entry, from: EntryDraft.opening(entry, now: at(360)).draft) { $0.side = .right }
        XCTAssertEqual(entry.side, .right, "it never switched, so “both” was only what was said")
        try save(entry, from: EntryDraft.opening(entry, now: at(360)).draft) { $0.startedAt = at(-20) }
        XCTAssertEqual(entry.startedAt, at(-20))
        XCTAssertNil(logbook.ongoingNursing(for: baby, in: context), "moving it doesn't start a timer")
        try save(entry, from: EntryDraft.opening(entry, now: at(360)).draft, minutes: 15)
        XCTAssertEqual(entry.endedAt, at(-5))
        XCTAssertEqual(entry.title(unit: .ounces, now: at(360)), "Nursed · right · 15m")
    }

    func testALengthThePartnerFilledInMeanwhileStays() throws {
        let entry = try nursedSaidTo111()
        let opened = EntryDraft.opening(entry, now: at(360)).draft
        entry.endedAt = at(12)
        try context.save()
        try save(entry, from: opened) { $0.note = "Sleepy" }
        XCTAssertEqual(entry.endedAt, at(12))
    }

    func testARunningTimerOpensAsRunning() throws {
        let nursing = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        let sleep = try logbook.add(EntryDraft(kind: .sleep, startedAt: at(5)), to: baby, in: context)
        for entry in [nursing, sleep] {
            let (draft, isRunning) = EntryDraft.opening(entry, now: at(40))
            XCTAssertTrue(isRunning, entry.kind.title)
            XCTAssertNil(draft.endedAt)
        }
        XCTAssertTrue(logbook.canStillBeAsleep(sleep, now: at(40)))
    }

    /// Both phones were offline and each timed it. The first is over by the
    /// time the second starts, as its row and every total say.
    func testATimerLeftOpenBehindANewerOneOpensAsOver() throws {
        for kind in [EntryKind.nursing, .sleep] {
            var drafts = [EntryDraft(kind: kind, startedAt: start), EntryDraft(kind: kind, startedAt: at(20))]
            if kind == .nursing {
                for index in drafts.indices {
                    drafts[index].side = .left
                    drafts[index].label = "left:\(Int(drafts[index].startedAt.timeIntervalSince1970))"
                }
            }
            let entries = try drafts.map { try logbook.add($0, to: baby, in: context) }
            let (draft, isRunning) = EntryDraft.opening(entries[0], now: at(300))
            XCTAssertFalse(isRunning, kind.title)
            XCTAssertEqual(draft.endedAt, at(20), kind.title)
            XCTAssertFalse(logbook.canStillBeAsleep(entries[0], now: at(300)), "no “Still asleep” for a nap she has slept since")
            XCTAssertTrue(EntryDraft.opening(entries[1], now: at(300)).isRunning)
            try save(entries[0], from: draft) { $0.note = "Fussy" }
            XCTAssertNil(entries[0].endedAt, "a note is only a note")
        }
    }

    func testMovingAForgottenSleepDoesNotRestartIt() throws {
        let later = at(48 * 60)
        let sleep = try logbook.add(EntryDraft(kind: .sleep, startedAt: start), to: baby, in: context)
        let opened = EntryDraft.opening(sleep, now: later).draft
        var edited = opened
        edited.startedAt = at(47 * 60)
        edited.editSleep(ongoing: false, wake: nil, latest: later)
        try logbook.update(sleep, from: opened, to: edited, in: context, now: later)
        XCTAssertEqual(sleep.endedAt, edited.startedAt)
        XCTAssertNil(logbook.currentSleep(for: baby, at: later, in: context))

        sleep.startedAt = start
        sleep.endedAt = at(47 * 60 + 30)
        try context.save()
        try logbook.update(sleep, from: opened, to: edited, in: context, now: later)
        XCTAssertEqual(sleep.endedAt, at(47 * 60 + 30))
    }

    /// Started two days ago and never stopped, with one switch after 8 minutes.
    func testAForgottenTimerOpensWithWhatWasRecorded() throws {
        let nursing = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        try logbook.switchNursingSide(nursing, at: at(8), in: context)
        let sleep = try logbook.add(EntryDraft(kind: .sleep, startedAt: start), to: baby, in: context)
        let later = at(48 * 60)
        XCTAssertFalse(EntryDraft.opening(nursing, now: later).isRunning)
        XCTAssertEqual(EntryDraft.opening(nursing, now: later).draft.endedAt, at(8))
        XCTAssertFalse(EntryDraft.opening(sleep, now: later).isRunning)
        XCTAssertEqual(EntryDraft.opening(sleep, now: later).draft.endedAt, start)
        XCTAssertFalse(logbook.canStillBeAsleep(sleep, now: later))
        try save(nursing, from: EntryDraft.opening(nursing, now: later).draft, minutes: 14)
        XCTAssertEqual(nursing.endedAt, at(14))
        XCTAssertNil(nursing.label)
        XCTAssertEqual(nursing.side, .both)
    }
}
