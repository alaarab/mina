import XCTest

final class FirstMinutesUITests: XCTestCase {
    /// The way every family starts: a name, then the first bottle.
    func testANewFamilyLogsItsFirstBottle() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-fresh-install"]
        app.launch()

        let name = app.textFields["Baby's name"]
        XCTAssertTrue(name.waitForExistence(timeout: 20), "a new install starts with the setup")
        name.tap()
        name.typeText("Ada\n")
        let start = app.buttons["Start Ada's log"]
        scroll(to: start, in: app)
        keep(app.screenshot(), "Setup, with a name")
        start.tap()

        XCTAssertTrue(app.navigationBars["Ada"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["Nothing logged yet"].waitForExistence(timeout: 15))
        let bottle = app.buttons["quick-log-bottle"]
        scroll(to: bottle, in: app)
        bottle.tap()

        let amount = app.buttons["3 ounces"]
        XCTAssertTrue(amount.waitForExistence(timeout: 15))
        amount.tap()
        app.buttons["Save bottle"].tap()

        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Bottle, 3 ounces")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15))
        scroll(to: row, in: app)
        XCTAssertFalse(app.staticTexts["Nothing logged yet"].exists)
        keep(app.screenshot(), "Today, with the first bottle")
        row.tap()
        XCTAssertTrue(app.navigationBars["Edit bottle"].waitForExistence(timeout: 15))
    }
}
