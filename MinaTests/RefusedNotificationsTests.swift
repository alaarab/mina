import XCTest
@testable import Mina

/// Before iOS 26 the feed reminder is all an iPhone has. During this parent's
/// own shift Today has to say when that wouldn't come either.
final class RefusedNotificationsTests: XCTestCase {
    private func gap(supported: Bool = false, reminders: Bool = true, refused: Bool = false, quiet: Bool = false) -> ShiftAlarmGap? {
        ShiftAlarmGap.find(isSupported: supported, isOn: supported, isBlocked: false, remindersOn: reminders, isRefused: refused, isQuiet: quiet)
    }

    /// The reminder was on, iOS had notifications off for Mina, and nothing on
    /// Today said that a whole night's feeds would come and go in silence.
    func testAReminderThatCannotComeIsSaid() {
        XCTAssertNil(gap())
        XCTAssertEqual(gap(refused: true), .refused)
        XCTAssertEqual(gap(reminders: false, refused: true), .unsupported, "turning it on comes first")
        XCTAssertNil(gap(supported: true, refused: true), "the alarm needs no notifications")
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        XCTAssertEqual(ShiftAlarmGap.refused.title(turn: now, now: now), "You're on, and notifications are off for Mina")
    }

    func testQuietHoursSilenceTheReminderToo() {
        XCTAssertEqual(gap(quiet: true), .quiet)
        XCTAssertEqual(gap(refused: true, quiet: true), .refused)
    }
}
