import CoreData
import XCTest
@testable import Mina

/// One nap was logged all day, and after nine Today said "short today" in the
/// warning color. It says that nobody writes sleep down, not that she hardly slept.
final class UnloggedSleepTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var baby: Baby!
    private let calendar = Calendar.current
    /// Ten in the evening.
    private var now: Date { at(0, 22) }

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: at(-60, 0), in: context)
        for day in -10...0 { for hour in [1, 7, 12, 17, 21] { try logbook.add(EntryDraft(kind: .bottle, startedAt: at(day, hour)), to: baby, in: context, save: false) } }
    }
    override func tearDown() { (baby, logbook) = (nil, nil) }

    private func at(_ day: Int, _ hour: Int) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: day, to: Date(timeIntervalSince1970: 1_780_000_000))!)!
    }

    private func sleep(_ day: Int, _ from: Int, _ hours: Double, for child: Baby? = nil) throws {
        var draft = EntryDraft(kind: .sleep, startedAt: at(day, from))
        draft.endedAt = draft.startedAt.addingTimeInterval(hours * 3600)
        try logbook.add(draft, to: child ?? baby, in: context, save: false)
    }

    /// The way Today asks. Fourteen hours is the guide's at this age.
    private func row(custom: [Goal.Kind: Double] = [:], now: Date? = nil) throws -> Goal {
        let now = now ?? self.now
        let summary = DaySummary(entries: logbook.entries(for: baby, from: at(-1, 0), in: context), day: now, now: now)
        let goals = Goals.evaluate(summary: summary, lastFeed: at(0, 21), stage: Guidance.stage(forAgeDays: 40), ageDays: 40,
                                   sleepBefore: logbook.sleepBefore(for: baby, now: now, in: context), custom: custom, unit: .ounces, now: now)
        return try XCTUnwrap(goals.first { $0.kind == .sleep })
    }

    func testOneNapADayIsNoVerdict() throws {
        for day in -7...0 { try sleep(day, 13, 1.5) }
        let row = try row()
        XCTAssertEqual(row.detail, "1h 30m logged · \(VolumeUnit.trim(row.target))h goal")
        XCTAssertEqual(row.status, .onTrack, "no warning color")
        XCTAssertEqual(row.value, 1.5, "the ring and the number stay")
        XCTAssertFalse(try self.row(now: at(0, 16)).detail.contains("behind"), "nor in the afternoon")
    }

    /// Known and left: nights of two thirds of the goal or more pass for all of
    /// her sleep. A family that logs ten hours each night, no naps, and has a
    /// goal of fourteen still reads "short today".
    func testAFamilyThatLogsOnlyTheNightsIsLeftAlone() throws {
        for day in -8...0 { try sleep(day, 0, 7) }
        XCTAssertEqual(try row().detail, "7h logged · \(VolumeUnit.trim(try row().target))h goal")
    }

    /// Three days out of seven, as the digest asks before it gives a daily number.
    func testAFamilyThatLogsSleepIsToldAsBefore() throws {
        try sleep(0, 13, 1.5)
        for day in [-7, -4] { try sleep(day, 0, 7); try sleep(day, 9, 5) }
        XCTAssertTrue(try row().detail.contains("logged"), "two days")
        try sleep(-8, 0, 7); try sleep(-8, 9, 5)
        XCTAssertTrue(try row().detail.contains("logged"), "one of them more than a week ago")
        try sleep(-1, 0, 7); try sleep(-1, 9, 5)
        XCTAssertEqual(try row().status, .short)
        XCTAssertTrue(try row().detail.hasSuffix("· short today"))
    }

    func testAGoalThatIsReachedIsDoneEitherWay() throws {
        try sleep(0, 1, 9)
        XCTAssertEqual(try row(custom: [.sleep: 8]).status, .done)
        XCTAssertTrue(try row(custom: [.sleep: 8]).detail.hasSuffix("· done"))
    }

    func testItIsAskedOfOneBaby() throws {
        let twin = try logbook.createBaby(name: "Kiley", birthDate: at(-60, 0), in: context)
        for day in -7...(-1) { try sleep(day, 0, 14, for: twin) }
        try sleep(0, 13, 1.5)
        XCTAssertEqual(try row().status, .onTrack)
        XCTAssertEqual(logbook.sleepBefore(for: twin, now: now, in: context), Array(repeating: 14 * 3600, count: 7))
    }
}
