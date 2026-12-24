import CoreData
import XCTest
@testable import Mina

/// What a spoken phrase leaves in the log.
final class SiriLoggingTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUp() { logbook = Logbook(persistence: PersistenceController(inMemory: true)) }
    override func tearDown() { logbook = nil; Prefs.lastNursingSide = nil }

    func testMinaNursedDoesNotStartATimer() throws {
        let baby = try logbook.createBaby(name: "Test", birthDate: now, in: context)
        let (spoken, stoppedTimer) = try LogNursingIntent.record(side: .left, minutes: nil, for: baby, in: context, logbook: logbook, now: now)
        XCTAssertFalse(stoppedTimer)
        XCTAssertEqual(spoken.endedAt, now)
        XCTAssertNil(logbook.ongoingNursing(for: baby, in: context), "a session that just finished is not still running")
        XCTAssertEqual(logbook.lastFeed(for: baby, in: context)?.title(unit: .ounces, now: now.addingTimeInterval(3600)), "Nursed · left")
        XCTAssertEqual(Prefs.suggestedNursingSide, .right)

        let (timed, _) = try LogNursingIntent.record(side: .right, minutes: 12, for: baby, in: context, logbook: logbook, now: now)
        XCTAssertEqual(timed.startedAt, now.addingTimeInterval(-12 * 60))
        XCTAssertEqual(timed.endedAt, now)
    }

    func testMinaNursedFinishesTheRunningTimer() throws {
        let baby = try logbook.createBaby(name: "Test", birthDate: now, in: context)
        try logbook.startNursing(side: .left, for: baby, at: now.addingTimeInterval(-840), in: context)
        let (finished, stoppedTimer) = try LogNursingIntent.record(side: .left, minutes: nil, for: baby, in: context, logbook: logbook, now: now)
        XCTAssertTrue(stoppedTimer)
        XCTAssertEqual(finished.endedAt, now)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 1, "one feed, not two")
    }

    func testATimerForgottenForADayIsNotThisFeed() throws {
        let baby = try logbook.createBaby(name: "Test", birthDate: now, in: context)
        try logbook.startNursing(side: .left, for: baby, at: now.addingTimeInterval(-86_400), in: context)
        let (_, stoppedTimer) = try LogNursingIntent.record(side: .right, minutes: nil, for: baby, in: context, logbook: logbook, now: now)
        XCTAssertFalse(stoppedTimer)
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 2)
    }

    func testUndoGoesToTheTwinThisPhoneLoggedForLast() throws {
        XCTAssertNil(UndoLastEntryIntent.lastLoggedBabyID(in: context))
        let mina = try logbook.createBaby(name: "Mina", birthDate: now, in: context)
        let olivia = try logbook.createBaby(name: "Olivia", birthDate: now, in: context)
        let first = try logbook.add(EntryDraft(kind: .bottle), to: mina, in: context)
        let second = try logbook.add(EntryDraft(kind: .bottle), to: olivia, in: context)
        let partners = try logbook.add(EntryDraft(kind: .diaper), to: mina, in: context)
        first.createdAt = now
        second.createdAt = now.addingTimeInterval(60)
        partners.createdAt = now.addingTimeInterval(120)
        partners.deviceID = "other-phone"
        try context.save()
        XCTAssertEqual(UndoLastEntryIntent.lastLoggedBabyID(in: context), olivia.id)
    }

    func testBothSidesReadAsWords() {
        XCTAssertEqual(NursingSide.left.spoken, "on the left")
        XCTAssertEqual(NursingSide.both.spoken, "on both sides")
    }
}
