import XCTest
@testable import Mina

/// "I'm up" is for the alarm that rang. iOS may start Mina for that tap, and
/// Mina reads the log first: by the time the tap counts, the alarm can have
/// moved on to a feed the partner has logged since.
@MainActor
final class LateStopTests: XCTestCase {
    private var before: [String: Any] = [:]
    override func setUp() async throws { before = SimulatedPhone.settings() }
    override func tearDown() async throws { SimulatedPhone.restore(before) }

    private func at(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    func testTheAlarmForAFeedLoggedMeanwhileStays() async throws {
        let sams = try SimulatedPhone("Sam"), kims = try SimulatedPhone("Kim")
        try await sams.bottle(at(0, 0), at: at(0, 5))
        sams.pass(at(3, 0))
        XCTAssertTrue(sams.isRinging)
        try await kims.bottle(at(2, 58), at: at(2, 59))
        try await sams.hears(from: kims, at: at(3, 1))
        try await sams.stop(at(3, 1))
        try await sams.refresh(at(3, 2))
        XCTAssertEqual(Array(sams.alarms.values), [at(5, 58)])
        await sams.use {
            let slot = FeedAlarmSlot(babyID: sams.baby.id!.uuidString)
            XCTAssertNil(slot.dismissedAt, "she has eaten, so there is nothing to ask")
        }
    }

    /// The feed logged meanwhile was in Kim's shift, so nothing was set for it here.
    func testTakingOverAfterItStillRings() async throws {
        let sams = try SimulatedPhone("Sam"), kims = try SimulatedPhone("Kim")
        try await sams.bottle(at(0, 0), at: at(0, 5))
        sams.pass(at(3, 0))
        try await kims.takeOver(at(2, 57))
        try await kims.bottle(at(2, 58), at: at(2, 59))
        try await sams.hears(from: kims, at: at(3, 1))
        XCTAssertEqual(sams.alarms.count, 0)
        try await sams.stop(at(3, 1))
        try await sams.takeOver(at(5, 0))
        XCTAssertEqual(Array(sams.alarms.values), [at(5, 58)])
    }

    func testTheOneThatRangIsStoppedAndStaysStopped() async throws {
        let sams = try SimulatedPhone("Sam")
        try await sams.bottle(at(0, 0), at: at(0, 5))
        sams.pass(at(3, 0))
        try await sams.stop(at(3, 1))
        try await sams.stop(at(3, 2))
        try await sams.refresh(at(3, 3))
        XCTAssertEqual(sams.alarms.count, 0)
        await sams.use { XCTAssertEqual(FeedAlarmSlot(babyID: sams.baby.id!.uuidString).dismissedAt, at(3, 2)) }
    }
}
