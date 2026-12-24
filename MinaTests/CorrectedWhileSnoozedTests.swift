import XCTest
@testable import Mina

/// The alarm goes off at 3:00 for a bottle logged at midnight. Ala snoozes it,
/// opens Mina and sees why: she drank that one at 1:00.
@MainActor
final class CorrectedWhileSnoozedTests: XCTestCase {
    private var alas: SimulatedPhone!
    private var before: [String: Any] = [:]

    override func setUp() async throws {
        before = SimulatedPhone.settings()
        alas = try SimulatedPhone("Ala")
    }

    override func tearDown() async throws {
        SimulatedPhone.restore(before)
        alas = nil
    }

    private func at(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    private func snoozeAtThree() async throws -> UUID {
        let feed = try await alas.bottle(at(0, 0), at: at(0, 10))
        alas.pass(at(3, 0))
        XCTAssertEqual(alas.rang, [at(3, 0)])
        alas.snooze(at(3, 1))
        return feed
    }

    /// The snooze rang at 3:11, was stopped on the Lock Screen, and nothing rang
    /// at 4:00: Mina doesn't run again until something is logged.
    func testItRingsWhenSheIsDueAndNotTenMinutesLater() async throws {
        let feed = try await snoozeAtThree()
        try await alas.correct(feed, to: at(1, 0), at: at(3, 3))
        alas.pass(at(4, 0))
        XCTAssertEqual(alas.rangAfterSnooze, [])
        XCTAssertEqual(alas.rang, [at(3, 0), at(4, 0)])
    }

    func testAFewMinutesLeaveTheSnooze() async throws {
        let feed = try await snoozeAtThree()
        try await alas.correct(feed, to: at(0, 10), at: at(3, 3))
        alas.pass(at(4, 0))
        XCTAssertEqual(alas.rangAfterSnooze, [at(3, 11)])
        XCTAssertEqual(alas.rang, [at(3, 0)])
    }

    func testSoDoesATimeThatMakesHerOverdue() async throws {
        let feed = try await snoozeAtThree()
        try await alas.correct(feed, to: at(0, 0).addingTimeInterval(-40 * 60), at: at(3, 3))
        alas.pass(at(4, 0))
        XCTAssertEqual(alas.rangAfterSnooze, [at(3, 11)])
    }
}
