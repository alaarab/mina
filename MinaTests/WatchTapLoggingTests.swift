import CoreData
import XCTest
@testable import Mina

@MainActor
final class WatchTapLoggingTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let earlier = Date.now.addingTimeInterval(-2 * 3600)

    override func setUp() async throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
    }

    override func tearDown() async throws {
        baby = nil
        logbook = nil
    }

    private func tap(_ action: String, at date: Date = .now, milliliters: Double? = nil) async throws -> String {
        try await WatchBridge.shared.perform(action, babyID: try XCTUnwrap(baby.id), at: date, milliliters: milliliters, logbook: logbook)
    }

    private func sleeps() -> [LogEntry] {
        context.refreshAllObjects()
        return logbook.entries(for: baby, from: .distantPast, in: context).filter { $0.kind == .sleep }
    }

    func testAWatchBottleMovesTheShiftsAfterTheSave() async throws {
        try Shifts.save([ShiftBlock(name: "Sam", deviceID: Prefs.deviceID, startMinute: 0, endMinute: 120, zone: "America/New_York")], to: baby, in: context)
        let before = Logbook.loggedHere
        defer { Logbook.loggedHere = before }
        Logbook.loggedHere = { entry, context in
            XCTAssertFalse(context.hasChanges)
            var london = Calendar.current
            london.timeZone = TimeZone(identifier: "Europe/London")!
            Shifts.follow(entry, in: context, calendar: london)
        }
        _ = try await tap("bottle")
        context.refreshAllObjects()
        XCTAssertEqual(Shifts.blocks(for: baby).first?.zone, "Europe/London")
    }

    func testALateBottleIsLoggedWhenItWasTappedAtTheAmountShown() async throws {
        _ = try await tap("bottle", at: earlier, milliliters: 100)
        let entry = try XCTUnwrap(logbook.entries(for: baby, from: .distantPast, in: context).first)
        XCTAssertEqual(try XCTUnwrap(entry.startedAt).timeIntervalSince(earlier), 0, accuracy: 0.001)
        XCTAssertEqual(entry.amountML, 100)
        XCTAssertEqual(try logbook.undoLastEntry(for: baby, in: context)?.kind, .bottle)
    }

    func testAQueuedNapStartsAndEndsWhenTapped() async throws {
        let first = try await tap("asleep", at: earlier)
        XCTAssertEqual(first, "Started sleep")
        let second = try await tap("awake", at: earlier.addingTimeInterval(3600))
        XCTAssertEqual(second, "Marked awake")
        let nap = try XCTUnwrap(sleeps().first)
        XCTAssertEqual(try XCTUnwrap(nap.duration()), 3600, accuracy: 0.001)
    }

    func testAStaleWatchNeverFlipsTheSleepTheOtherWay() async throws {
        let alreadyAwake = try await tap("awake")
        XCTAssertEqual(alreadyAwake, "Already awake", "the partner ended it first; the 1.1.1 toggle started a new sleep here")
        XCTAssertTrue(sleeps().isEmpty)
        _ = try await tap("asleep", at: earlier)
        let alreadyAsleep = try await tap("asleep")
        XCTAssertEqual(alreadyAsleep, "Already asleep")
        XCTAssertEqual(sleeps().count, 1)
        let tooEarly = try await tap("awake", at: earlier.addingTimeInterval(-3600))
        XCTAssertEqual(tooEarly, "Already awake", "a tap from before this nap doesn't end it")
        XCTAssertTrue(try XCTUnwrap(sleeps().first).isOngoingSleep)
    }

    func testLateWakeDoesNotExtendAnOlderOpenTimer() async throws {
        try logbook.add(EntryDraft(kind: .sleep, startedAt: earlier), to: baby, in: context)
        var newer = EntryDraft(kind: .sleep, startedAt: earlier + 1800)
        newer.endedAt = earlier + 3600
        try logbook.add(newer, to: baby, in: context)
        let reply = try await tap("awake", at: earlier + 3660)
        XCTAssertEqual(reply, "Already awake")
        XCTAssertTrue(try XCTUnwrap(sleeps().last).isOngoingSleep)
    }

    func testALateAsleepTapDoesNotReopenTheNapThePartnerLogged() async throws {
        var draft = EntryDraft(kind: .sleep, startedAt: earlier.addingTimeInterval(120))
        draft.endedAt = earlier.addingTimeInterval(3600)
        try logbook.add(draft, to: baby, in: context)
        let reply = try await tap("asleep", at: earlier)
        XCTAssertEqual(reply, "Already logged")
        XCTAssertEqual(sleeps().count, 1)
    }
}
