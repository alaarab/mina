import CoreData
import XCTest
@testable import Mina

/// One entry, open in the editor here while the other phone changes it. Save
/// writes what this parent changed and leaves the rest.
final class SharedEditTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        baby = try logbook.createBaby(name: "Test", birthDate: start, in: context)
    }
    override func tearDown() { Prefs.lastNursingSide = nil }

    private func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    private func add(_ kind: EntryKind, minutes: Double? = nil, _ configure: (inout EntryDraft) -> Void = { _ in }) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: start)
        draft.endedAt = minutes.map(at)
        configure(&draft)
        return try logbook.add(draft, to: baby, in: context)
    }

    /// Opens the editor, lets the other phone's change sync in, then saves.
    private func edit(_ entry: LogEntry, stopNursingAt end: Date? = nil, meanwhile: (LogEntry) throws -> Void, _ change: (inout EntryDraft) -> Void) throws {
        let opened = EntryDraft(entry: entry)
        try meanwhile(entry)
        try context.save()
        var edited = opened
        change(&edited)
        try logbook.update(entry, from: opened, to: edited, stopNursingAt: end, in: context)
    }

    func testCorrectingTheTimeKeepsThePartnersAmountAndNote() throws {
        let entry = try add(.bottle) { $0.amountML = 90 }
        try edit(entry) { $0.amountML = 120; $0.note = "Finished the rest" } _: { $0.startedAt = at(-5) }
        XCTAssertEqual(entry.startedAt, at(-5))
        XCTAssertEqual(entry.amountML, 120)
        XCTAssertEqual(entry.note, "Finished the rest")
    }

    func testTheParentSavingWinsTheSameField() throws {
        let entry = try add(.bottle) { $0.amountML = 90; $0.note = "Fussy" }
        try edit(entry) { $0.amountML = 120; $0.note = "Finished the rest" } _: { $0.amountML = 100; $0.note = "" }
        XCTAssertEqual(entry.amountML, 100)
        XCTAssertNil(entry.note, "cleared on purpose")
    }

    func testAWakeTimeAndABedtimeFromTwoPhonesBothCount() throws {
        let entry = try add(.sleep, minutes: 60)
        try edit(entry) { $0.endedAt = at(75) } _: { $0.startedAt = at(-10) }
        XCTAssertEqual([entry.startedAt, entry.endedAt], [at(-10), at(75)])
        try edit(entry) { $0.endedAt = at(20) } _: { $0.startedAt = at(30) }
        XCTAssertEqual([entry.startedAt, entry.endedAt], [at(30), at(30)], "never over before it began")
    }

    func testMovingBedtimePastTheOldWakeTimeKeepsTheNewOne() throws {
        let entry = try add(.sleep, minutes: 30)
        try edit(entry) { $0.endedAt = at(90) } _: {
            $0.startedAt = at(45)
            $0.editSleep(ongoing: false, wake: nil, latest: at(120))
        }
        XCTAssertEqual([entry.startedAt, entry.endedAt], [at(45), at(90)])
    }

    /// Fixing when she fell asleep must not wake her, or put her back to sleep.
    func testASleepEndedMeanwhileStaysEnded() throws {
        let entry = try add(.sleep)
        try edit(entry) { $0.endedAt = at(40) } _: { $0.startedAt = at(-10) }
        XCTAssertEqual([entry.startedAt, entry.endedAt], [at(-10), at(40)])
    }

    func testStillAsleepChecksAgainWhenSaving() throws {
        let entry = try add(.sleep, minutes: 40)
        XCTAssertTrue(logbook.canStillBeAsleep(entry, now: at(45)))
        XCTAssertThrowsError(try edit(entry) { _ in
            try logbook.add(EntryDraft(kind: .sleep, startedAt: at(60)), to: baby, in: context)
        } _: { $0.endedAt = nil; $0.note = "Fussy" }) {
            XCTAssertEqual(SaveTrouble.words(for: $0), UndoRefusal.sleptSince.errorDescription)
        }
        XCTAssertEqual(entry.endedAt, at(40))
        XCTAssertNil(entry.note)
        XCTAssertEqual(logbook.ongoingSleep(for: baby, in: context)?.startedAt, at(60))
    }

    func testStillAsleepCanReopenTheLatestSleep() throws {
        let entry = try add(.sleep, minutes: 40)
        try edit(entry) { _ in } _: { $0.endedAt = nil }
        XCTAssertNil(entry.endedAt)
    }

    /// Nursing and tummy time are a start and a length on screen.
    func testMovingASessionKeepsThePartnersLength() throws {
        for kind in [EntryKind.nursing, .tummyTime] {
            let entry = try add(kind, minutes: 15) { $0.side = .left }
            try edit(entry) { $0.endedAt = at(20) } _: { $0.startedAt = at(-5); $0.endedAt = at(10) }
            XCTAssertEqual([entry.startedAt, entry.endedAt], [at(-5), at(15)], "\(kind)")
            try edit(entry) { $0.startedAt = at(0); $0.endedAt = at(20) } _: { $0.endedAt = at(5) }
            XCTAssertEqual([entry.startedAt, entry.endedAt], [at(0), at(10)], "\(kind)")
        }
    }

    func testMovingTummyTimeRefusesAMergedEndInTheFuture() throws {
        let entry = try add(.tummyTime, minutes: 5)
        let opened = EntryDraft(entry: entry)
        var edited = opened
        edited.startedAt = at(20)
        edited.endedAt = at(25)
        entry.endedAt = at(25)
        try context.save()
        XCTAssertThrowsError(try logbook.update(entry, from: opened, to: edited, in: context, now: at(30))) {
            XCTAssertEqual(SaveTrouble.words(for: $0), UndoRefusal.changedSince.errorDescription)
        }
        XCTAssertFalse(context.hasChanges)
        XCTAssertEqual([entry.startedAt, entry.endedAt], [at(0), at(25)])
    }

    func testAFoodAndItsAllergensAreTwoFields() throws {
        let entry = try add(.solid) { $0.label = SolidMetadata.encode(food: "Avocado", allergens: []) }
        try edit(entry) { $0.label = SolidMetadata.encode(food: "Avocado toast", allergens: []) } _: {
            $0.label = SolidMetadata.encode(food: "Avocado", allergens: ["Wheat"])
        }
        let solid = SolidMetadata.decode(entry.label)
        XCTAssertEqual(solid.food, "Avocado toast")
        XCTAssertEqual(solid.allergens, ["Wheat"])
    }

    // MARK: A running nursing timer

    func testATimerSwitchedMeanwhileKeepsItsSwitch() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        try edit(entry) { try logbook.switchNursingSide($0, at: at(10), in: context) } _: { $0.startedAt = at(-5); $0.note = "Sleepy" }
        XCTAssertTrue(entry.isOngoingNursing)
        XCTAssertEqual(entry.side, .both)
        try logbook.endNursing(entry, at: at(20), in: context)
        XCTAssertEqual(entry.label, "left 15m · right 10m")
        XCTAssertEqual(entry.note, "Sleepy")
    }

    func testATimerStoppedMeanwhileStaysStopped() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        try edit(entry) { try logbook.endNursing($0, at: at(12), in: context) } _: { $0.note = "Sleepy" }
        XCTAssertEqual(entry.endedAt, at(12))
        XCTAssertEqual(entry.label, "left 12m")
        XCTAssertEqual(entry.note, "Sleepy")
    }

    /// Both stopped it. The end being saved wins, and the other's split goes.
    func testATimerStoppedOnBothPhones() throws {
        let entry = try logbook.startNursing(side: .left, for: baby, at: start, in: context)
        try edit(entry, stopNursingAt: at(20)) { try logbook.endNursing($0, at: at(12), in: context) } _: { _ in }
        XCTAssertEqual(entry.duration(), 20 * 60)
        XCTAssertNil(entry.label)
    }

    // MARK: Pictures

    @MainActor func testRemovingAPhotoCancelsTheReplacementBeforeItReturns() async throws {
        let entry = try add(.note) {
            $0.note = "First smile"
            $0.photo = EntryPhoto(full: Data([1, 2]), thumb: Data([1]))
        }
        let opened = EntryDraft(entry: entry)
        var edited = opened, preparing = true
        let finished = expectation(description: "Replacement returned")
        var job: Task<Void, Never>?
        job = Task {
            defer { finished.fulfill() }
            await PhotoPreparation.load {
                await Task.yield()
                PhotoPreparation.remove(job, photo: &edited.photo, preparing: &preparing)
                return EntryPhoto(full: Data([3, 4]), thumb: Data([3]))
            } apply: { edited.photo = $0 }
        }
        await fulfillment(of: [finished], timeout: 5)
        XCTAssertFalse(preparing)
        XCTAssertNil(edited.photo)
        try logbook.update(entry, from: opened, to: edited, in: context)
        XCTAssertNil(entry.photo)
        XCTAssertNil(entry.photoThumb)
    }

    func testThePartnersPictureStaysAndSoDoesOneStillComing() throws {
        let photo = EntryPhoto(full: Data([1, 2, 3, 4]), thumb: Data([1, 2]))
        let entry = try add(.note) { $0.note = "Rash" }
        try edit(entry) { $0.photo = photo.full; $0.photoThumb = photo.thumb } _: { $0.note = "Rash on her cheek" }
        XCTAssertEqual(entry.photo, photo.full)

        entry.photo = nil // only the small one is here
        try edit(entry) { _ in } _: { $0.note = "Better" }
        XCTAssertEqual(entry.photoThumb, photo.thumb)
        XCTAssertNil(entry.photo)
        try edit(entry) { _ in } _: { $0.photo = nil }
        XCTAssertNil(entry.photoThumb, "removed on purpose")
    }

    /// What keeps a swipe down from closing the editor.
    func testANewOrReplacedPictureIsNoticed() {
        var opened = EntryDraft(kind: .note)
        var draft = opened
        XCTAssertFalse(draft.hasNewPhoto(since: opened))
        draft.photo = EntryPhoto(full: Data([1]), thumb: Data([1]))
        XCTAssertTrue(draft.hasNewPhoto(since: opened))
        opened = draft
        XCTAssertFalse(draft.hasNewPhoto(since: opened))
        draft.photo = EntryPhoto(full: Data([2]), thumb: Data([2]))
        XCTAssertTrue(draft.hasNewPhoto(since: opened), "replaced")
        draft.photo = nil
        XCTAssertFalse(draft.hasNewPhoto(since: opened), "the entry still has the one that was removed")
    }

    /// Opening an entry and saving it is not a change.
    func testSavingWithoutAChangeWritesNothing() throws {
        let sessions = [try add(.nursing, minutes: 15) { $0.side = .both; $0.label = "left 8m · right 7m" },
                        try add(.sleep, minutes: 61.7), try add(.solid) { $0.label = "Avocado" }, try add(.tummyTime, minutes: 4.3)]
        for entry in sessions {
            let before = [entry.startedAt, entry.endedAt], label = entry.label
            try edit(entry) { _ in } _: { _ in }
            XCTAssertEqual([entry.startedAt, entry.endedAt], before)
            XCTAssertEqual(entry.label, label)
        }
    }
}
