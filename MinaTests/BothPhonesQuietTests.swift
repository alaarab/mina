import XCTest
@testable import Mina

/// Both parents have quiet hours, and nobody is on. At 11 PM each phone said that
/// alarms "go only to the other phone", so both went to sleep and nothing rang. No
/// phone knows how the other is set, so none may promise anything for it.
final class BothPhonesQuietTests: XCTestCase {
    private func underNobodysOn(isOn: Bool = true, isForHer: Bool = true, many: Bool = false, until: Date? = nil) -> String {
        ShiftAlarmGap.nobodyOn(isSupported: true, isOn: isOn, isBlocked: false, remindersOn: false, isRefused: false, isForHer: isForHer, isQuiet: true, hasManyPhones: many, until: until)
    }

    private func beforeAnyShift(isForHer: Bool = true, many: Bool = false) -> String {
        ShiftAlarmGap.beforeAnyShift(isSupported: true, isOn: true, isBlocked: false, remindersOn: false, isRefused: false, isForHer: isForHer, isQuiet: true, hasManyPhones: many)
    }

    func testAQuietPhoneSaysWhatTheOtherOneNeedsToRing() {
        for text in [underNobodysOn(), underNobodysOn(isOn: false), beforeAnyShift()] {
            XCTAssertEqual(text, "Only the other phone can ring, if its alarm is on and it isn't quiet too")
        }
        for text in [underNobodysOn(many: true), beforeAnyShift(many: true)] {
            XCTAssertEqual(text, "Only the other phones can ring, if their alarms are on and they aren't quiet too")
        }
    }

    func testUntilTheNextShift() {
        let nine = Date(timeIntervalSince1970: 1_780_000_000)
        XCTAssertEqual(underNobodysOn(until: nine), "Until \(Format.time(nine)), only the other phone can ring, if its alarm is on and it isn't quiet too")
    }

    /// Alarms are off for her here, for her age or by hand: there is only what the other parent logs.
    func testWithoutAnAlarmForHerItIsAboutAlerts() {
        for text in [underNobodysOn(isForHer: false), beforeAnyShift(isForHer: false)] {
            XCTAssertEqual(text, "Alerts go only to the other phone, unless it's quiet too")
        }
    }
}
