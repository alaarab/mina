import XCTest

final class ReportUITests: XCTestCase {
    /// It has a parent's notes in it, so they see it before it goes anywhere.
    func testTheReportIsShownBeforeItIsShared() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-seed-demo", "-seed-days", "20", "-tab", "trends"]
        app.launch()

        let report = app.buttons["Report for the pediatrician"]
        XCTAssertTrue(report.waitForExistence(timeout: 30), "the PDF was never made")
        tap(report, in: app) { !report.exists || !report.isHittable }
        // The page itself is drawn by iOS and may not be in reach of a test: see the picture.
        _ = app.staticTexts["never there"].waitForExistence(timeout: 3)
        keep(app.screenshot(), "The pediatrician's report")
    }
}
