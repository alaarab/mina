import XCTest
@testable import Mina

/// The alarm goes off at 3:00 for a bottle logged at midnight. Sam snoozes it,
/// opens Mina and sees why: she drank that one at 1:00.
@MainActor
final class CorrectedWhileSnoozedTests: XCTestCase {
    private var sams: SimulatedPhone!
    private var before: [String: Any] = [:]

    override func setUp() async throws {
        before = SimulatedPhone.settings()
        sams = try SimulatedPhone("Sam")
    }

    override func tearDown() async throws {
        SimulatedPhone.restore(before)
        sams = nil
    }

    private func at(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    private func snoozeAtThree() async throws -> UUID {
        let feed = try await sams.bottle(at(0, 0), at: at(0, 10))
        sams.pass(at(3, 0))
        XCTAssertEqual(sams.rang, [at(3, 0)])
        sams.snooze(at(3, 1))
        return feed
    }

    /// The snooze rang at 3:11, was stopped on the Lock Screen, and nothing rang
    /// at 4:00: Mina doesn't run again until something is logged.
    func testItRingsWhenSheIsDueAndNotTenMinutesLater() async throws {
        let feed = try await snoozeAtThree()
        try await sams.correct(feed, to: at(1, 0), at: at(3, 3))
        sams.pass(at(4, 0))
        XCTAssertEqual(sams.rangAfterSnooze, [])
        XCTAssertEqual(sams.rang, [at(3, 0), at(4, 0)])
    }

    func testAFewMinutesLeaveTheSnooze() async throws {
        let feed = try await snoozeAtThree()
        try await sams.correct(feed, to: at(0, 10), at: at(3, 3))
        sams.pass(at(4, 0))
        XCTAssertEqual(sams.rangAfterSnooze, [at(3, 11)])
        XCTAssertEqual(sams.rang, [at(3, 0)])
    }

    func testSoDoesATimeThatMakesHerOverdue() async throws {
        let feed = try await snoozeAtThree()
        try await sams.correct(feed, to: at(0, 0).addingTimeInterval(-40 * 60), at: at(3, 3))
        sams.pass(at(4, 0))
        XCTAssertEqual(sams.rangAfterSnooze, [at(3, 11)])
    }
}
