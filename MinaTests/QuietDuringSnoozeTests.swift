import XCTest
@testable import Mina

/// Sam snoozes at 21:56, and Quiet hours start at 22:00. Today says "rings again
/// within 10 min", and it did unless something was logged in between.
@MainActor
final class QuietDuringSnoozeTests: XCTestCase {
    private var before: [String: Any] = [:]
    override func setUp() async throws {
        before = SimulatedPhone.settings()
        Prefs.defaults.set(true, forKey: Quiet.hoursOnKey)
    }
    override func tearDown() async throws {
        Prefs.defaults.removeObject(forKey: Quiet.hoursOnKey)
        SimulatedPhone.restore(before)
    }

    private func at(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    }

    func testTheSnoozeComesBackWhenQuietHoursStart() async throws {
        let sams = try SimulatedPhone("Sam")
        try await sams.bottle(at(18, 55), at: at(19, 0))
        sams.pass(at(21, 55))
        sams.snooze(at(21, 56))
        try await sams.refresh(at(22, 2))   // a wet diaper, from Control Center
        sams.pass(at(22, 10))
        XCTAssertEqual(sams.rangAfterSnooze, [at(22, 6)])
    }

    func testAPauseByHandEndsTheSnooze() async throws {
        let sams = try SimulatedPhone("Sam")
        try await sams.bottle(at(18, 55), at: at(19, 0))
        sams.pass(at(21, 55))
        sams.snooze(at(21, 56))
        try await sams.pause(until: at(23, 0), at: at(21, 58))
        sams.pass(at(22, 10))
        XCTAssertEqual(sams.rangAfterSnooze, [])
        XCTAssertEqual(sams.alarms.count, 0)
    }
}
