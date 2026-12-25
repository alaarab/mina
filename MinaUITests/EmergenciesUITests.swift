import XCTest

/// Mac time is scarce, so each launch checks all it can: together under three
/// minutes. The numbers are only looked at, a tap would ask to dial.
final class EmergenciesUITests: XCTestCase {
    private let regular = "UICTContentSizeCategoryL", largest = "UICTContentSizeCategoryAccessibilityXXXL"

    /// 23 days old: the signs of illness in a newborn come before everything else.
    func testEmergencies() {
        let app = launch(days: 10, size: regular, "-tab", "guide")
        openFromTheGuide(app, name: "default text")
        checkTheTop(of: app, first: "Signs she's ill, in her first month", then: "Trouble breathing, or blue or gray lips", name: "default text")
        jump(to: "A burn", in: app, name: "default text")
    }

    /// 31 days old, and the page is some 27 screens tall. Ask leads to it before
    /// anything is typed and with the keyboard up.
    func testEmergenciesAtAccessibilityTextSize() {
        let name = "accessibility XXXL", app = launch(days: 20, size: largest, "-open", "ask")
        let bar = app.buttons["Emergencies: whom to call"].firstMatch
        XCTAssertTrue(bar.waitForExistence(timeout: 20))
        XCTAssertLessThan(bar.frame.height, app.frame.height / 8, "one line in every size")
        keep(app.screenshot(), "Ask, \(name)")
        labelled("Question", in: app).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(bar.isHittable, "with the keyboard up")
        keep(app.screenshot(), "Ask, keyboard, \(name)")
        tap(bar, in: app) { app.navigationBars["Emergencies"].exists }
        checkTheTop(of: app, first: "Trouble breathing, or blue or gray lips", then: "Signs she's ill, in her first month", name: name)
        jump(to: "A seizure", in: app, name: name)

        app.navigationBars["Emergencies"].buttons.firstMatch.tap()
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        tap(done, in: app) { !bar.exists }
        app.tabBars.buttons["Guide"].tap()
        openFromTheGuide(app, name: name)
    }

    /// 911 may ring nobody there, so there is nothing to tap and the words come first.
    func testEmergenciesOutsideTheUS() {
        let app = launch(days: 20, size: regular, region: "en_GB", "-tab", "guide")
        XCTAssertTrue(app.scrollViews["guide-stage-picker"].waitForExistence(timeout: 20))
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "When to call emergency services")).firstMatch, in: app) { app.navigationBars["Emergencies"].exists }
        XCTAssertTrue(app.staticTexts["Call your local emergency number."].isHittable)
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "Call 911", "Call Poison Control")).firstMatch.exists)
        keep(app.screenshot(), "Emergencies, top, region GB")
    }

    // MARK: Steps

    /// On a log of its own: the one other tests share keeps the birthday it was first made with.
    private func launch(days: Int, size: String, region: String = "en_US", _ more: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-fresh-install", "-seed-demo", "-seed-days", "\(days)", "-UIPreferredContentSizeCategoryName", size, "-AppleLocale", region] + more
        app.launch()
        return app
    }

    private func openFromTheGuide(_ app: XCUIApplication, name: String) {
        XCTAssertTrue(app.scrollViews["guide-stage-picker"].waitForExistence(timeout: 20))
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "When to call 911")).firstMatch
        XCTAssertTrue(card.isHittable, "no scrolling to find it")
        tap(card, in: app) { app.navigationBars["Emergencies"].exists }
    }

    /// The number to call is there without scrolling, and the list under it starts with what fits her age.
    private func checkTheTop(of app: XCUIApplication, first: String, then: String, name: String) {
        let call = labelled("Call 911", in: app)
        XCTAssertTrue(call.exists && call.isHittable, "before anything there is to read")
        keep(app.screenshot(), "Emergencies, top, \(name)")
        let early = app.buttons[first].firstMatch, late = app.buttons[then].firstMatch
        XCTAssertTrue(early.exists && late.exists)
        XCTAssertGreaterThan(early.frame.minY, call.frame.maxY)
        XCTAssertLessThan(early.frame.minY, late.frame.minY)
    }

    /// One tap in the list, and the topic's heading is on the screen.
    private func jump(to title: String, in app: XCUIApplication, name: String) {
        // The row's own text has the same label and comes first.
        let row = app.buttons[title].firstMatch, texts = app.staticTexts.matching(NSPredicate(format: "label == %@", title))
        scroll(to: row, in: app)
        XCTAssertGreaterThanOrEqual(row.frame.height, 44)
        keep(app.screenshot(), "Emergencies, the list, \(name)")
        XCTAssertGreaterThan(texts.count, 1, "in the list, and over its lines")
        let top = app.navigationBars["Emergencies"].frame.maxY, middle = app.frame.midY
        // By where they are: iOS 26 lays its fade over the top 170 points, and calls what is under it
        // covered. And by both texts: the last of them, asked for by its number, was never found up here.
        tap(row, in: app) {
            let places = texts.allElementsBoundByIndex.map(\.frame)
            let isThere = places.contains { $0.maxY < 0 } && places.contains { $0.minY >= top && $0.minY < middle }
            if !isThere { print("\(title) is at \(places), and the screen begins at \(top)") }
            return isThere
        }
        keep(app.screenshot(), "Emergencies, \(title), \(name)")
    }

    private func labelled(_ label: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }
}
