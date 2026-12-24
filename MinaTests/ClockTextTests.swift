import XCTest
@testable import Mina

/// A phone set to 24-hour time is told times of day that way everywhere.
final class ClockTextTests: XCTestCase {
    /// The menu offered "Until 7 AM", and the banner it led to said "Quiet until 07:00".
    func testThePauseIsOfferedInTheWordsOfItsBanner() {
        let now = Date.now
        let morning = Quiet.Pause.morning.until(from: now)
        XCTAssertEqual(Quiet.Pause.morning.title, "Until \(Format.time(morning))")
    }

    func testTheDigestIsAnnouncedInThePhonesTime() {
        let message = NotificationAsk.Reason.digest.message
        XCTAssertTrue(message.hasPrefix("On Sundays at \(Format.time(WeeklyDigest.nextFireDate())), "), message)
    }
    /// Settings said "from 10 PM to 6 AM", and "4 oz bottle at 2:15 PM".
    func testAnHourIsWrittenInThePhonesTime() {
        let day = Calendar.current.startOfDay(for: .now)
        func at(_ hour: Int, _ minute: Int) -> String { Format.time(Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day)!) }
        XCTAssertEqual(Format.time(hour: 14, minute: 15), at(14, 15))
        XCTAssertEqual(NightMode.hours, "\(at(22, 0)) to \(at(6, 0))")
    }
}
