import CoreData
import XCTest
@testable import Mina

/// A row must say about an open timer what Today and the totals say.
final class OpenTimerTitleTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let now = Date(timeIntervalSince1970: 1_780_000_000)
    private func ago(_ hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        baby = try logbook.createBaby(name: "Mina", birthDate: ago(1000), in: context)
    }

    @discardableResult
    private func sleep(from start: Date, to end: Date? = nil) throws -> LogEntry {
        var draft = EntryDraft(kind: .sleep, startedAt: start)
        draft.endedAt = end
        return try logbook.add(draft, to: baby, in: context)
    }

    private func title(_ entry: LogEntry) -> String { entry.title(unit: .ounces, now: now) }

    func testOnlyTheRunningSleepIsSleeping() throws {
        let running = try sleep(from: ago(1.5))
        XCTAssertEqual(title(running), "Sleeping · 1h 30m")
        try logbook.endSleep(for: baby, at: now, in: context)
        XCTAssertEqual(title(running), "Sleep · 1h 30m")
    }

    func testASleepNobodyEndedForDaysHasNoLength() throws {
        let forgotten = try sleep(from: ago(72))
        XCTAssertEqual(title(forgotten), "Sleep", "not \"Sleeping · 72h\"")
        XCTAssertEqual(forgotten.duration(now: now), 0)
        try logbook.endSleep(for: baby, at: now, in: context)
        XCTAssertEqual(title(forgotten), "Sleep", "and stopping it makes up none")
    }

    /// Mom's phone and Dad's both timed the nap; Dad ended his.
    func testANapLeftOpenOnTheOtherPhoneEndsWhereTheNextStarts() throws {
        let mom = try sleep(from: ago(11))
        let dad = try sleep(from: ago(10.75), to: ago(10))
        XCTAssertEqual(title(mom), "Sleep · 15m")
        XCTAssertEqual(title(dad), "Sleep · 45m")
        try logbook.endSleep(for: baby, at: now, in: context)
        XCTAssertEqual(title(mom), "Sleep · 15m")
    }

    func testATwinsSleepSaysNothingAboutHers() throws {
        let hers = try sleep(from: ago(2))
        let twin = try logbook.createBaby(name: "Olivia", birthDate: ago(1000), in: context)
        try logbook.add(EntryDraft(kind: .sleep, startedAt: ago(1)), to: twin, in: context)
        XCTAssertEqual(title(hers), "Sleeping · 2h")
    }

    func testNursingKeepsOnlyWhatWasTimed() throws {
        let timer = try logbook.startNursing(side: .left, for: baby, at: ago(30), in: context)
        try logbook.switchNursingSide(timer, at: ago(29.75), in: context)
        XCTAssertEqual(timer.title(unit: .ounces, now: ago(29.5)), "Nursing · both · 30m")
        XCTAssertEqual(title(timer), "Nursed · both · 15m", "left on for a day")
        // "Mina nursed on the left" said to 1.1.1 has no end and no side log.
        var draft = EntryDraft(kind: .nursing, startedAt: ago(3))
        draft.side = .left
        let spoken = try logbook.add(draft, to: baby, in: context)
        spoken.endedAt = nil
        XCTAssertEqual(title(spoken), "Nursed · left")
    }
}
