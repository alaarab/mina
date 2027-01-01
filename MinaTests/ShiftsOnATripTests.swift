import CoreData
import XCTest
@testable import Mina

/// Sam is on from 9 PM to 2 AM and Kim until 7, as agreed at home in New York. Then one
/// of them flies, or all of them do.
final class ShiftsOnATripTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var before: [String: Any?] = [:]
    private let zone = NSTimeZone.default

    override func setUpWithError() throws {
        for key in [Prefs.nameKey, Prefs.deviceIDKey] { before[key] = Prefs.defaults.object(forKey: key) }
        be("Sam")
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: newYork.date(from: DateComponents(year: 2026, month: 3, day: 10))!, in: context)
        baby.shiftsJSON = Self.savedBy111
    }

    override func tearDown() {
        for (key, value) in before { Prefs.defaults.set(value, forKey: key) }
        NSTimeZone.default = zone
        (baby, logbook) = (nil, nil)
    }

    private static let savedBy111 = #"[{"id":"0A0A0A0A-1111-4111-8111-111111111111","name":"Sam","deviceID":"Sams-phone","startMinute":1260,"endMinute":120},"#
        + #"{"id":"0B0B0B0B-1111-4111-8111-111111111111","name":"Kim","deviceID":"Kims-phone","startMinute":120,"endMinute":420}]"#

    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }
    private var newYork: Calendar { calendar("America/New_York") }
    private var berlin: Calendar { calendar("Europe/Berlin") }
    private var london: Calendar { calendar("Europe/London") }
    /// June 10 by that clock.
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 10, by calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour, minute: minute))!
    }
    private func be(_ name: String) {
        Prefs.defaults.set(name, forKey: Prefs.nameKey)
        Prefs.defaults.set("\(name)s-phone", forKey: Prefs.deviceIDKey)
    }
    /// Somebody logs it on their phone, which shows this clock.
    @discardableResult
    private func log(_ kind: EntryKind, by name: String, at now: Date, _ clock: Calendar, started: Date? = nil, _ change: (inout EntryDraft) -> Void = { _ in }) throws -> LogEntry {
        be(name)
        var draft = EntryDraft(kind: kind, startedAt: started ?? now)
        change(&draft)
        let entry = try logbook.add(draft, to: baby, in: context)
        entry.createdAt = now
        Shifts.follow(entry, in: context, now: now, calendar: clock)
        be("Sam")
        return entry
    }
    private var zones: Set<String?> { Set(Shifts.blocks(for: baby).map(\.zone)) }

    /// Who of the two rings, each phone going by its own clock.
    private func on(at date: Date, sams: Calendar, kims: Calendar) -> Set<String> {
        var on: Set<String> = []
        for (name, clock) in [("Sam", sams), ("Kim", kims)] {
            be(name)
            if Shifts.thisPhoneIsOn(for: baby, at: date, calendar: clock) { on.insert(name) }
        }
        be("Sam")
        return on
    }

    // MARK: Kim is away

    /// At 10 PM in New York it is 4 AM for Kim. Sam's phone said Sam, and Kim's said Kim; at
    /// 3 AM it is 9 AM there, and Kim's phone said everybody while Sam's said Kim.
    func testBothPhonesSayTheSameWhileKimIsInBerlin() throws {
        try log(.bottle, by: "Sam", at: at(18, by: newYork), newYork)
        for minutes in stride(from: 0, to: 24 * 60, by: 10) {
            let date = at(12, by: newYork).addingTimeInterval(Double(minutes) * 60), hour = newYork.component(.hour, from: date)
            let agreed: Set<String> = hour >= 21 || hour < 2 ? ["Sam"] : hour < 7 ? ["Kim"] : ["Sam", "Kim"]
            XCTAssertEqual(on(at: date, sams: newYork, kims: berlin), agreed, "\(date)")
        }
    }

    /// What it was, and still is with a schedule no phone of this version has logged since.
    func testWithoutAClockInItEachWentByItsOwn() {
        XCTAssertEqual(on(at: at(16, by: newYork), sams: newYork, kims: berlin), ["Sam"])
        XCTAssertEqual(on(at: at(20, 30, by: newYork), sams: newYork, kims: berlin), ["Sam", "Kim"])
    }

    /// Kim in California: 11 PM to 4 AM there is 2 to 7 AM at home. From midnight to 2 AM at home it was
    /// Sam's on both, and from 2 to 5 AM each phone said it was the other's turn.
    func testNobodyWasOnWithKimInCalifornia() throws {
        let west = calendar("America/Los_Angeles"), three = at(3, day: 11, by: newYork)
        XCTAssertEqual(on(at: three, sams: newYork, kims: west), [], "each left her to the other")
        try log(.diaper, by: "Sam", at: at(20, by: newYork), newYork)
        XCTAssertEqual(on(at: three, sams: newYork, kims: west), ["Kim"])
    }

    func testWhatKimWritesFromThereDoesntMoveHer() throws {
        try log(.bottle, by: "Sam", at: at(18, by: newYork), newYork)
        try log(.pumping, by: "Kim", at: at(19, by: newYork), berlin)
        try log(.note, by: "Kim", at: at(19, by: newYork), berlin) { $0.note = "Ask about the rash" }
        try log(.sleep, by: "Kim", at: at(19, by: newYork), berlin) { $0.label = "nanit:1" }
        try log(.bottle, by: "Kim", at: at(19, by: newYork), berlin, started: at(9, by: newYork))
        XCTAssertEqual(zones, ["America/New_York"])
    }

    // MARK: They all go

    func testTheShiftsComeAlong() throws {
        try log(.bottle, by: "Sam", at: at(18, by: newYork), newYork)
        // Landed at 7 AM. Until something is logged both phones still say the same.
        XCTAssertEqual(on(at: at(3, day: 11, by: newYork), sams: london, kims: london), ["Kim"])
        try log(.diaper, by: "Kim", at: at(9, day: 11, by: london), london)
        XCTAssertEqual(zones, ["Europe/London"])
        XCTAssertEqual(on(at: at(22, day: 11, by: london), sams: london, kims: london), ["Sam"])
        XCTAssertEqual(on(at: at(3, day: 12, by: london), sams: london, kims: london), ["Kim"])
        XCTAssertEqual(Shifts.nextTurn(for: baby, from: at(12, day: 11, by: london), calendar: london), at(21, day: 11, by: london))
        XCTAssertEqual(Shifts.howLong(for: baby, now: at(22, day: 11, by: london), calendar: london), "until \(Format.time(at(2, day: 12, by: london)))")
    }

    func testANapTimedUntilNowCounts() throws {
        try log(.sleep, by: "Sam", at: at(11, by: london), london, started: at(8, by: london)) { $0.endedAt = self.at(10, 50, by: self.london) }
        XCTAssertEqual(zones, ["Europe/London"])
    }

    // MARK: What is saved

    func testEqualSummerOffsetsCanHaveDifferentWinterHours() throws {
        let destination = calendar("America/Puerto_Rico")
        try log(.bottle, by: "A", at: at(18, by: newYork), newYork)
        XCTAssertEqual(zones, ["America/New_York"])
        try log(.diaper, by: "A", at: at(19, by: destination), destination)
        XCTAssertEqual(zones, ["America/Puerto_Rico"])
    }

    func testNothingIsSavedForAnotherNameOfOneClock() throws {
        try log(.bottle, by: "Sam", at: at(18, by: newYork), newYork)
        let saved = baby.shiftsJSON
        try log(.bottle, by: "B", at: at(21, by: newYork), calendar("America/Toronto"))
        XCTAssertEqual(baby.shiftsJSON, saved)
        try log(.bottle, by: "Kim", at: at(23, by: newYork), newYork)
        XCTAssertEqual(baby.shiftsJSON, saved)
    }

    func testAFamilyWithoutAScheduleHasNothingSaved() throws {
        for none in [nil, "[]"] {
            baby.shiftsJSON = none
            try log(.bottle, by: "Sam", at: at(18, by: newYork), newYork)
            XCTAssertEqual(baby.shiftsJSON, none)
        }
    }

    func testWhoMayOnlyLookSavesNothing() throws {
        struct No: Error {}
        let entry = try logbook.add(EntryDraft(kind: .bottle, startedAt: at(18, by: newYork)), to: baby, in: context)
        Shifts.follow(entry, in: context, now: at(18, by: newYork), calendar: newYork) { _ in throw No() }
        XCTAssertEqual(baby.shiftsJSON, Self.savedBy111)
    }

    /// `ShiftBlock` as 1.1.1 has it (4fbace4).
    private struct BlockOf111: Codable {
        var id = UUID()
        var name: String
        var deviceID: String?
        var startMinute: Int
        var endMinute: Int
    }

    func testAPhoneOn111ReadsItAndMayTakeItOut() throws {
        try log(.bottle, by: "Sam", at: at(18, by: newYork), newYork)
        let there = try JSONDecoder().decode([BlockOf111].self, from: Data(XCTUnwrap(baby.shiftsJSON).utf8))
        XCTAssertEqual(there.map(\.name), ["Sam", "Kim"])
        XCTAssertEqual(there.map(\.startMinute), [21 * 60, 2 * 60])
        baby.shiftsJSON = String(decoding: try JSONEncoder().encode(there), as: UTF8.self)
        XCTAssertEqual(zones, [nil])
        XCTAssertEqual(on(at: at(3, by: newYork), sams: newYork, kims: newYork), ["Kim"])
        try log(.bottle, by: "Sam", at: at(21, by: newYork), newYork)
        XCTAssertEqual(zones, ["America/New_York"])
    }

    /// Who types it may be anywhere, so it has no clock until she is logged. One that Kim adds
    /// from Berlin after that is on hers.
    func testAScheduleFromTheSettingsScreen() throws {
        baby.shiftsJSON = nil
        NSTimeZone.default = berlin.timeZone
        let sams = ShiftBlock(name: "Sam", deviceID: "Sams-phone", startMinute: 21 * 60, endMinute: 2 * 60)
        try Shifts.save([sams], to: baby, in: context)
        XCTAssertEqual(zones, [nil])
        try log(.bottle, by: "Sam", at: at(18, by: newYork), newYork)
        try Shifts.save(Shifts.blocks(for: baby) + [ShiftBlock(name: "Kim", deviceID: "Kims-phone", startMinute: 2 * 60, endMinute: 7 * 60)], to: baby, in: context)
        XCTAssertEqual(zones, ["America/New_York"])
        XCTAssertEqual(Shifts.blocks(for: baby).count, 2)
    }

    func testAZoneThisPhoneDoesntKnow() {
        baby.shiftsJSON = Self.savedBy111.replacingOccurrences(of: #""endMinute""#, with: #""zone":"Mars/Olympus","endMinute""#)
        XCTAssertEqual(on(at: at(3, by: newYork), sams: newYork, kims: newYork), ["Kim"])
    }
}

@MainActor
final class NightWithKimAwayTests: XCTestCase {
    private var before: [String: Any] = [:]
    private let zone = NSTimeZone.default

    override func setUp() async throws { before = SimulatedPhone.settings() }

    override func tearDown() async throws {
        SimulatedPhone.restore(before)
        NSTimeZone.default = zone
    }

    /// The alarm itself, with Kim in California. Sam logs every feed. Minutes each due feed waited.
    func testEveryFeedOfTheNightRings() async throws {
        let (sams, kims) = (try SimulatedPhone("Sam"), try SimulatedPhone("Kim"))
        var newYork = Calendar(identifier: .gregorian), west = newYork
        newYork.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        west.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let evening = try XCTUnwrap(newYork.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 19)))
        var late: [Double] = []
        for fed in stride(from: evening, through: evening.addingTimeInterval(8 * 3600), by: 1800) {
            NSTimeZone.default = newYork.timeZone
            try SimulatedPhone.startTheNight(sams, kims, kinds: [.alarm, .alarm], scheduled: true, evening: fed.addingTimeInterval(-3 * 3600))
            // Sam's phone has logged for her at home, and the schedule has come to Kim's.
            try await sams.use {
                let entry = try sams.logbook.add(EntryDraft(kind: .diaper, startedAt: fed), to: sams.baby, in: sams.context)
                Shifts.follow(entry, in: sams.context, now: fed, calendar: newYork)
                sams.context.delete(entry)
            }
            kims.baby.shiftsJSON = sams.baby.shiftsJSON
            try await sams.bottle(fed, at: fed)
            NSTimeZone.default = west.timeZone
            try await kims.hears(from: sams, at: fed.addingTimeInterval(60))
            let due = fed.addingTimeInterval(3 * 3600)
            sams.pass(due.addingTimeInterval(3600))
            kims.pass(due.addingTimeInterval(3600))
            let first = try XCTUnwrap((sams.rang + kims.rang).filter { $0 >= due }.min(), "nobody is woken for the feed after \(fed)")
            late.append(first.timeIntervalSince(due) / 60)
        }
        XCTAssertEqual(Set(late), [0], "each phone said it was the other's turn, and Sam's rang half an hour late")
    }
}
