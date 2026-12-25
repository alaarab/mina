import XCTest

/// A tap on the widget with the idea of the day. The tap itself is iOS's; `-open ideas` starts where Mina is told of it.
final class IdeaWidgetUITests: XCTestCase {
    func testItOpensLearningAndPlayAtHerAgeAndGoesBack() {
        let app = XCUIApplication()
        app.launchArguments = ["-seed-demo", "-open", "ideas"]
        app.launch()
        let title = app.navigationBars["Learning & play"]
        XCTAssertTrue(title.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["development-2"].isSelected, "she is a few weeks old")
        title.buttons["Done"].tap()
        wait(for: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: title)], timeout: 15)
        XCTAssertFalse(title.waitForExistence(timeout: 3), "opened once")
    }
}
