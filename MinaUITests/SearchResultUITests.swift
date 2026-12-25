import XCTest

/// A result tapped in the phone's own search. The tap itself is iOS's; `-open-entry` starts where Mina is told of it.
final class SearchResultUITests: XCTestCase {
    func testItOpensThatEntryOnceTheScreenIsFree() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-seed-demo", "-open", "bottle", "-open-entry", "bottle"]
        app.launch()
        let save = app.buttons["Save bottle"], editor = app.navigationBars["Edit bottle"]
        XCTAssertTrue(save.waitForExistence(timeout: 20))
        XCTAssertFalse(editor.waitForExistence(timeout: 2), "over the bottle being logged it would be lost")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 15))
        app.buttons["Cancel"].firstMatch.tap()
        wait(for: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: editor)], timeout: 15)
        XCTAssertFalse(editor.waitForExistence(timeout: 2), "opened once")
    }

    func testOneDeletedSinceIsSaid() {
        let app = XCUIApplication()
        app.launchArguments = ["-seed-demo", "-open-entry", "gone"]
        app.launch()
        let alert = app.alerts["That entry isn't here"]
        XCTAssertTrue(alert.waitForExistence(timeout: 20))
        alert.buttons["OK"].tap()
        XCTAssertFalse(alert.waitForExistence(timeout: 3), "said once")
    }
}
