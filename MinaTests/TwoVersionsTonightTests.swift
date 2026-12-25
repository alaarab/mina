import CoreData
import XCTest
@testable import Mina

/// One phone has this version, the other still 1.1.1, for as long as it takes.
/// Sam is on from 9 PM to 2 AM and Kim until 7. In every one of those nights
/// each feed that comes due has to ring somewhere.
@MainActor
final class TwoVersionsTonightTests: XCTestCase {
    private var sams: SimulatedPhone!
    private var kims: SimulatedPhone!
    private var before: [String: Any] = [:]

    override func setUp() async throws { before = SimulatedPhone.settings() }

    override func tearDown() async throws {
        SimulatedPhone.restore(before)
        (sams, kims) = (nil, nil)
    }

    private func at(_ hour: Int, _ minute: Int = 0) -> Date {
        let evening = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))
        return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: hour >= 12 ? evening.addingTimeInterval(-43_200) : evening)!
    }

    /// What 1.1.1 did each time it heard of a feed, `MinaApp.startServices`: whoever
    /// was on at that moment got the alarm for it, and the other phone lost its own.
    private func alarmOn111(_ phone: SimulatedPhone, fed: Date, heard: Date) async -> Date? {
        await phone.use { Shifts.thisPhoneIsOn(for: phone.baby, at: heard) } ? fed.addingTimeInterval(3 * 3600) : nil
    }

    /// Minutes from when she was due until something rang. The last feed was at
    /// `fed`, logged 10 minutes later by whoever is on, and both phones hear of it.
    private func late(fed: Date, updated: SimulatedPhone, other: SimulatedPhone) async throws -> Double? {
        let heard = fed.addingTimeInterval(600), due = fed.addingTimeInterval(3 * 3600)
        let entry = try updated.logbook.add(EntryDraft(kind: .bottle, startedAt: fed), to: updated.baby, in: updated.context)
        (entry.createdAt, entry.deviceID) = (heard, other.deviceID)
        try updated.context.save()
        try await updated.refresh(heard)
        updated.pass(due.addingTimeInterval(3600))
        let rings = await updated.rang + [alarmOn111(other, fed: fed, heard: heard)].compactMap { $0 }
        return rings.filter { $0 >= due }.min().map { $0.timeIntervalSince(due) / 60 }
    }

    private func lateFeeds(updated name: String) async throws -> [String: Double] {
        (sams, kims) = (try SimulatedPhone("Sam"), try SimulatedPhone("Kim"))
        var found: [String: Double] = [:]
        // Up to the last one that is due by the end of Kim's shift.
        for fed in stride(from: at(21, 30), through: at(3, 30), by: 1800) {
            try SimulatedPhone.startTheNight(sams, kims, kinds: [.alarm, .alarm], scheduled: true, evening: at(18, 30))
            let phones = name == "Sam" ? (sams!, kims!) : (kims!, sams!)
            let minutes = try await late(fed: fed, updated: phones.0, other: phones.1)
            XCTAssertNotNil(minutes, "only \(name)'s phone was updated, and nobody is woken for the feed after \(Format.time(fed))")
            if minutes != 0 { found[Format.time(fed)] = minutes }
        }
        return found
    }

    /// 1.1.1 on Kim's phone takes no notice of a feed in Sam's shift, so the one
    /// that is due in hers rings on Sam's, as the backup.
    func testWithOnlyTheFirstPhoneUpdatedAFeedAcrossTheHandoverRingsHalfAnHourLate() async throws {
        let late = try await lateFeeds(updated: "Sam")
        XCTAssertEqual(late, Dictionary(uniqueKeysWithValues: [at(23, 0), at(23, 30), at(0, 0), at(0, 30), at(1, 0), at(1, 30)].map { (Format.time($0), 30.0) }))
    }

    /// Then both ring for those, Sam's from habit.
    func testWithOnlyTheSecondPhoneUpdatedEveryFeedRingsOnTime() async throws {
        let late = try await lateFeeds(updated: "Kim")
        XCTAssertEqual(late, [:])
    }
}
