import XCTest

final class CalendarUITests: XCTestCase {
    /// A day in the month, then a row under it: both are how a parent gets back
    /// to something logged yesterday.
    func testADayAndItsRowOpen() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-seed-demo", "-seed-days", "20", "-tab", "calendar"]
        app.launch()
        XCTAssertTrue(app.buttons["Previous month"].waitForExistence(timeout: 20))

        let yesterday = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -1, to: .now))
        if !Calendar.current.isDate(yesterday, equalTo: .now, toGranularity: .month) { app.buttons["Previous month"].tap() }
        // With the comma, or "September 1" is also September 10.
        let name = yesterday.formatted(.dateTime.month(.wide).day()) + ","
        let day = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: 20), "no button for \(name)")
        XCTAssertGreaterThanOrEqual(day.frame.height, 44)
        tap(day, in: app) { day.isSelected }
        keep(app.screenshot(), "Calendar, yesterday")

        // The demo writes this note yesterday afternoon.
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Vitamin D drops")).firstMatch
        scroll(to: row, in: app)
        tap(row, in: app) { app.navigationBars["Edit note"].exists }
        app.buttons["Cancel"].tap()
    }
}
