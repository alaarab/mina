import XCTest
@testable import Mina

/// The feed alarm is on, and iOS has alarms turned off for Mina: answered with
/// "Don't Allow", or switched off in the iPhone's settings months later. Most
/// families have no shifts, and then only the bottom of Settings said so.
final class BlockedAlarmTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    private func today(turn: Date? = nil, supported: Bool = true, on: Bool = true, blocked: Bool = true, dismissed: Bool = false, blockedDismissed: Bool = false) -> ShiftAlarmGap.Notice? {
        ShiftAlarmGap.onToday(turn: turn, now: now, isSupported: supported, isOn: on, isBlocked: blocked, remindersOn: false, isQuiet: { _ in false },
                              dismissed: dismissed, blockedDismissed: blockedDismissed)
    }

    func testTodaySaysSoWithoutAnyShifts() {
        XCTAssertEqual(today(), .init(gap: .blocked, turn: nil))
        XCTAssertEqual(today()?.title(now: now), "Your feed alarm can't ring")
        XCTAssertEqual(today()?.detail, "Alarms are off for Mina in this iPhone's settings.")
        XCTAssertEqual(today(turn: now.addingTimeInterval(13 * 3600)), .init(gap: .blocked, turn: nil), "a turn that is too far off to be mentioned")
    }

    func testAParentWhoDoesNotWantAnAlarmIsNotTold() {
        XCTAssertNil(today(blocked: false))
        XCTAssertNil(today(on: false))
        XCTAssertNil(today(supported: false))
        XCTAssertNil(today(blockedDismissed: true))
    }

    func testAShiftIsStillAboutTheShift() {
        XCTAssertEqual(today(turn: now), .init(gap: .blocked, turn: now))
        XCTAssertEqual(today(turn: now)?.title(now: now), "Your feed alarm can't ring")
        XCTAssertEqual(today(turn: now)?.detail, "Alarms are off for Mina in this iPhone's settings. Your partner's alarm won't ring on time during your shift.")
        XCTAssertEqual(today(turn: now, on: false), .init(gap: .off, turn: now))
        XCTAssertNil(today(turn: now, on: false, dismissed: true))
        XCTAssertEqual(today(turn: now, dismissed: true), .init(gap: .blocked, turn: nil), "waved away when the alarm was off; now it is on")
    }
}
