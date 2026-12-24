import CoreData
import XCTest
@testable import Mina

/// A timer nobody stopped must not fill the day's totals, and stopping it must
/// not make them jump: `DaySummary` ends an open timer where `Logbook` would.
final class OpenTimerTotalsTests: XCTestCase {
    private var persistence: PersistenceController!
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private var zoned: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return result
    }

    override func setUpWithError() throws {
        try startOver()
    }

    private func startOver() throws {
        persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = persistence.container.viewContext
        baby = try logbook.createBaby(name: "Test", birthDate: at(1), in: context)
    }

    private func at(_ day: Int, _ hour: Double = 0) throws -> Date {
        try XCTUnwrap(zoned.date(from: DateComponents(year: 2026, month: 9, day: day))).addingTimeInterval(hour * 3600)
    }

    @discardableResult
    private func addTimer(_ kind: EntryKind, from start: Date, to end: Date? = nil, label: String? = nil) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: start)
        if kind == .nursing { draft.side = .left; draft.label = label ?? "left:\(Int(start.timeIntervalSince1970))" }
        draft.endedAt = end
        return try logbook.add(draft, to: baby, in: context, save: false)
    }

    private func summary(_ day: Int, now: Date) throws -> DaySummary {
        DaySummary(entries: logbook.entries(for: baby, from: .distantPast, in: context), day: try at(day), now: now, calendar: zoned)
    }

    func testALeftoverSleepStopsWhereTheNextOneStarts() throws {
        try addTimer(.sleep, from: at(20, 9))                       // Mom's, never ended
        try addTimer(.sleep, from: at(20, 9.25), to: at(20, 10))    // Dad's, ended
        XCTAssertEqual(try summary(20, now: at(20, 20)).sleepSeconds, 3600, "not eleven hours")
        XCTAssertEqual(try summary(20, now: at(20, 20)).sleeps, 1)
    }

    func testASleepNobodyEndedForADayCountsForNothing() throws {
        try addTimer(.sleep, from: at(18, 20))
        XCTAssertEqual(try summary(19, now: at(19, 6)).sleepSeconds, 6 * 3600, "still running")
        for day in 18...20 { XCTAssertEqual(try summary(day, now: at(20, 21)).sleepSeconds, 0, "the \(day)th") }
    }

    func testNursingTimersCountOnlyWhatWasTimed() throws {
        // 1.1.1 left "Mina nursed on the left" open, with no side log.
        let spoken = try addTimer(.nursing, from: at(20, 8), to: at(20, 8))
        spoken.endedAt = nil; spoken.label = nil
        XCTAssertEqual(try summary(20, now: at(20, 20)).nursingSeconds, 0)
        XCTAssertEqual(try summary(20, now: at(20, 20)).feeds, 1)
        // Left on after a switch at twenty minutes, and she nursed again that evening.
        let start = try at(20, 9)
        try addTimer(.nursing, from: start, label: "left:\(Int(start.timeIntervalSince1970))|right:\(Int(start.timeIntervalSince1970) + 1200)")
        try addTimer(.nursing, from: at(20, 19.75))
        XCTAssertEqual(try summary(20, now: at(20, 20)).nursingSeconds, 1200 + 900)
    }

    /// Any mix of open and closed timers: "Woke up" and "Done nursing" change no total.
    func testStoppingTheTimersLeavesTheTotalsAlone() throws {
        var random = SeededGenerator(seed: 20)
        for round in 0..<300 {
            try startOver()
            let now = try at(20, 12)
            for _ in 0..<Int.random(in: 1...7, using: &random) {
                let kind = [EntryKind.sleep, .nursing].randomElement(using: &random)!
                let start = now.addingTimeInterval(-Double(Int.random(in: 1...(80 * 4), using: &random)) * 900)
                let length = Double(Int.random(in: 1...12, using: &random)) * 900
                let end = Bool.random(using: &random) ? min(now, start.addingTimeInterval(length)) : nil
                try addTimer(kind, from: start, to: end)
            }
            let before = try (16...20).map { try summary($0, now: now) }
            _ = try logbook.endSleep(for: baby, at: now, in: context)
            if let nursing = logbook.ongoingNursing(for: baby, in: context) { try logbook.endNursing(nursing, at: now, in: context) }
            for (day, was) in zip(16...20, before) {
                let after = try summary(day, now: now)
                XCTAssertEqual(was.sleepSeconds, after.sleepSeconds, "round \(round), sleep on the \(day)th")
                XCTAssertEqual(was.nursingSeconds, after.nursingSeconds, "round \(round), nursing on the \(day)th")
            }
        }
    }
}

/// The same "random" rounds on every run, so a failure can be found again.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
