import XCTest

/// Ten months of everything written down, 5,000 entries in one log. Every other test here
/// has 400 at most, and a parent opens Mina twenty times a day with whatever has come
/// together. Nothing is timed: a slow Mac would fail it for no reason. How long the launch
/// took is in the console, after "launch:", and so is every question to the log.
final class YearOfEntriesUITests: XCTestCase {
    func testMinaOpensOnFiveThousandEntries() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-fresh-install", "-update-from-1.1.1", "-seed-days", "310", "-appearance", "light", "-AppleLocale", "en_US"]
        app.launchArguments += ["-com.apple.CoreData.SQLDebug", "1"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Ada"].waitForExistence(timeout: 90), "her log isn't there:\n\(app.debugDescription)")
        allowAlarms("Long log, iOS asks about alarms")
        func fed() -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "Fed 1 hour", "Bottle, 3.5 ounces")).firstMatch
        }
        XCTAssertTrue(fed().waitForExistence(timeout: 30), "the last feed")
        keep(app.screenshot(), "Long log, Today")

        // The two screens that read the most of it, and the search that reads all of it.
        for name in ["Trends", "Calendar"] {
            let tab = app.tabBars.buttons[name]
            tap(tab, in: app) { tab.isSelected || app.navigationBars[name].exists }
            RunLoop.current.run(until: .now.addingTimeInterval(1))
            keep(app.screenshot(), "Long log, \(name)")
        }
        tap(app.buttons["History"].firstMatch, in: app) { app.navigationBars["History"].exists }
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        tap(search, in: app) { app.keyboards.firstMatch.exists }
        search.typeText("dog")
        let note = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Laughed at the dog"))
        XCTAssertTrue(note.firstMatch.waitForExistence(timeout: 30), "her notes about the dog")
        keep(app.screenshot(), "Long log, search")

        // Most of the twenty times, Mina is still there behind another app.
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(note.firstMatch.waitForExistence(timeout: 30), "what was found is still there")
        keep(app.screenshot(), "Long log, back in Mina")
    }
}
