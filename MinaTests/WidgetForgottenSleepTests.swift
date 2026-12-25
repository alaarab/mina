import XCTest
@testable import Mina

/// The last entry of a widget's timeline stands there until iOS draws it again.
final class WidgetForgottenSleepTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    /// After a day Mina, the watch and Siri say that she is awake. "Asleep 31 hr" stayed on the widget.
    func testANapNobodyEndedStopsAfterADayThereToo() {
        let since = now.addingTimeInterval(-3 * 3600)
        let drawn = WidgetTimeline.dates(from: now) + [WidgetTimeline.late(from: now)]
        let dates = WidgetTimeline.dates(drawn, asleepSince: since)
        XCTAssertEqual(Array(dates.dropLast()), drawn)
        XCTAssertTrue(Logbook.isForgotten(since, at: dates.last!))
        XCTAssertEqual(dates.last!.timeIntervalSince(since), Logbook.forgottenAfter, accuracy: 2)
    }

    func testOtherwiseNothingIsAdded() {
        let drawn = [now, now.addingTimeInterval(1800)]
        XCTAssertEqual(WidgetTimeline.dates(drawn, asleepSince: nil), drawn)
        XCTAssertEqual(WidgetTimeline.dates(drawn, asleepSince: now.addingTimeInterval(-3 * 86_400)), drawn, "long forgotten")
        XCTAssertEqual(WidgetTimeline.dates([], asleepSince: now), [])
    }
}
