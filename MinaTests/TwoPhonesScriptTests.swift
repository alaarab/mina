import CoreData
import XCTest
@testable import Mina

/// docs/two-phones.md, steps 1 to 4 and 9, as a parent plays them before a release: what
/// it says must happen, happens here. Change that page with these.
@MainActor
final class TwoPhonesScriptTests: XCTestCase {
    private var a: SimulatedPhone!
    private var b: SimulatedPhone!
    private var before: [String: Any] = [:]
    /// Her last feed, and when the alarm for it is due.
    private let fed = Calendar.current.date(from: DateComponents(year: 2026, month: 5, day: 28, hour: 12))!
    private var due: Date { fed.addingTimeInterval(3 * 3600) }

    override func setUp() async throws {
        before = SimulatedPhone.settings()
        a = try SimulatedPhone("Sam")
        b = try SimulatedPhone("Kim")
        try SimulatedPhone.startTheNight(a, b, kinds: [.alarm, .alarm], scheduled: false, evening: fed)
        for phone in [a!, b!] { try await phone.refresh(minutes(-12)) }
    }

    override func tearDown() async throws {
        SimulatedPhone.restore(before)
        (a, b) = (nil, nil)
    }

    private func minutes(_ minutes: Double) -> Date { due.addingTimeInterval(minutes * 60) }

    /// The line under the last feed.
    private func says(_ phone: SimulatedPhone, _ now: Date) async throws -> String? {
        phone.pass(now)
        return try await phone.use {
            let outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: phone.logbook, in: phone.context, for: phone.baby, now: now))
            return NextAlarm.find(for: outlook, held: Array(phone.alarms.keys), snoozed: Array(phone.snoozed.keys), pending: [], isSupported: true, now: now)?.text
        }
    }

    func testThePage() async throws {
        // Getting ready: nobody is on, and both would ring.
        for phone in [a!, b!] {
            let line = try await says(phone, minutes(-12))
            XCTAssertEqual(line, "Alarm at \(Format.time(due))")
        }
        // "I'm on", on A.
        try await a.takeOver(minutes(-10))
        try await b.hears(from: a, at: minutes(-9))
        var lineA = try await says(a, minutes(-9)), lineB = try await says(b, minutes(-9))
        XCTAssertEqual(lineA, "Alarm at \(Format.time(due))")
        XCTAssertEqual(lineB, "No alarm on this phone: Sam is on at \(Format.time(due))")

        // 1 and 2: A rings, B doesn't.
        for phone in [a!, b!] { try await phone.refresh(minutes(0.2)) }
        XCTAssertTrue(a.isRinging)
        XCTAssertTrue(b.alarms.isEmpty)
        try await a.stop(minutes(0.5))

        // 3: "Hand off", and B rings within a few minutes, locked on the table.
        try await a.handOff(minutes(1))
        lineA = try await says(a, minutes(1))
        XCTAssertEqual(lineA, "Backup alarm at \(Format.time(minutes(30)))")
        try await b.hears(from: a, at: minutes(2))
        b.pass(minutes(5))
        XCTAssertTrue(b.isRinging)

        // 4: snoozed on B, fed on A. B stays quiet, and both have the next one.
        b.snooze(minutes(5))
        try await a.bottle(minutes(6), at: minutes(6))
        try await b.hears(from: a, at: minutes(7))
        b.pass(minutes(40))
        XCTAssertEqual(b.rangAfterSnooze, [])
        let next = "Alarm at \(Format.time(minutes(6 + 180)))"
        lineA = try await says(a, minutes(40))
        lineB = try await says(b, minutes(40))
        XCTAssertEqual([lineA, lineB], [next, next])
        for phone in [a!, b!] { XCTAssertFalse(phone.isRinging) }
    }

    /// 9: A has 4 hours and is on until 2 h 10 after the feed, and B has 2 and is on from
    /// then. Each is set after the feed, as on the page, where both rang until then.
    func testAfterDifferentTimes() async throws {
        for phone in [a!, b!] { phone.gapMinutes = 120 }
        let feed = minutes(6)
        func after(_ minutes: Double) -> Date { feed.addingTimeInterval(minutes * 60) }
        try await a.bottle(feed, at: feed)
        try await b.hears(from: a, at: after(1))
        a.gapMinutes = 240
        try await a.refresh(after(20), onScreen: true)
        func minute(_ date: Date) -> Int { Calendar.current.component(.hour, from: date) * 60 + Calendar.current.component(.minute, from: date) }
        var shifts = [ShiftBlock(name: "Sam", deviceID: a.deviceID, startMinute: minute(after(-40)), endMinute: minute(after(130)))]
        for (count, kims) in [[], [ShiftBlock(name: "Kim", deviceID: b.deviceID, startMinute: minute(after(130)), endMinute: minute(after(310)))]].enumerated() {
            shifts += kims
            for phone in [a!, b!] {
                phone.baby.shiftsJSON = String(data: try JSONEncoder().encode(shifts), encoding: .utf8)
                try phone.context.save()
                try await phone.refresh(after(21 + Double(count)))
            }
        }
        let line = try await says(b, after(25)), rings = try XCTUnwrap(b.alarms.values.first)
        XCTAssertEqual(line, "Backup alarm at \(Format.time(rings)), for Sam's shift")
        XCTAssertTrue((after(130)...after(160)).contains(rings), "\(rings.timeIntervalSince(feed) / 60) minutes after the feed")
        for phone in [a!, b!] { try await phone.refresh(after(161)) }
        XCTAssertTrue(b.isRinging)
        XCTAssertFalse(a.isRinging)
    }

    /// "If B stays silent": A rings again, half an hour after she was due.
    func testWhenTheHandOffDoesNotArrive() async throws {
        try await a.takeOver(minutes(-10))
        try await b.hears(from: a, at: minutes(-9))
        try await a.stop(minutes(0.5))
        try await a.handOff(minutes(1))
        for phone in [a!, b!] { phone.pass(minutes(31)) }
        XCTAssertFalse(b.isRinging)
        XCTAssertTrue(a.isRinging)
        XCTAssertEqual(a.rang.last, minutes(30))
    }
}
