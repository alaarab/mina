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
}
