import XCTest

final class LaunchUITests: XCTestCase {
    /// iOS hands an invite over once. The word that it failed was asked for while
    /// "What's new" covered the screen, and iOS drops a second alert or sheet.
    func testAFailedInviteIsStillSaidAfterWhatsNew() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-seed-demo", "-seed-days", "20", "-open", "whats-new", "-sharing-error", "The invite needs the internet."]
        app.launch()

        let later = app.buttons["Later"]
        XCTAssertTrue(later.waitForExistence(timeout: 20))
        XCTAssertFalse(app.alerts.firstMatch.waitForExistence(timeout: 2), "over the sheet it would be lost")
        later.tap()

        let alert = app.alerts["Sharing problem"]
        XCTAssertTrue(alert.waitForExistence(timeout: 15))
        XCTAssertTrue(alert.staticTexts["The invite needs the internet."].exists)
        alert.buttons["OK"].tap()
        wait(for: [expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: alert)], timeout: 15)
        XCTAssertFalse(alert.waitForExistence(timeout: 2), "said once")
    }
}
