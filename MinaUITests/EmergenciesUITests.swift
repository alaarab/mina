import XCTest

final class EmergenciesUITests: XCTestCase {
    func testEmergencies() { open(size: "UICTContentSizeCategoryL", name: "default text") }
    func testEmergenciesAtAccessibilityTextSize() { open(size: "UICTContentSizeCategoryAccessibilityXXXL", name: "accessibility XXXL") }

    func testAskAlwaysLeadsToEmergencies() { ask(size: "UICTContentSizeCategoryL", name: "default text") }
    func testAskAlwaysLeadsToEmergenciesAtAccessibilityTextSize() { ask(size: "UICTContentSizeCategoryAccessibilityXXXL", name: "accessibility XXXL") }

    /// Before anything is typed, and with the keyboard up.
    private func ask(size: String, name: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-seed-demo", "-seed-days", "20", "-UIPreferredContentSizeCategoryName", size, "-AppleLocale", "en_US"]
        app.launch()
        let open = app.buttons["Ask"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 20))
        let bar = app.buttons["Emergencies: whom to call"].firstMatch
        tap(open, in: app) { bar.exists }
        XCTAssertTrue(bar.isHittable)
        XCTAssertLessThan(bar.frame.height, app.frame.height / 8, "one line in every size")
        keep(app.screenshot(), "Ask, \(name)")
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Question")).firstMatch.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(bar.isHittable, "with the keyboard up")
        keep(app.screenshot(), "Ask, keyboard, \(name)")
        tap(bar, in: app) { app.navigationBars["Emergencies"].exists }
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Call 911")).firstMatch.isHittable, "the call is one tap away")
    }

    /// 911 may ring nobody there, so there is nothing to tap and the words come first.
    func testEmergenciesOutsideTheUS() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-seed-demo", "-seed-days", "20", "-tab", "guide", "-AppleLocale", "en_GB"]
        app.launch()
        XCTAssertTrue(app.scrollViews["guide-stage-picker"].waitForExistence(timeout: 20))
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "When to call emergency services")).firstMatch, in: app) { app.navigationBars["Emergencies"].exists }
        XCTAssertTrue(app.staticTexts["Call your local emergency number."].isHittable)
        XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ OR label BEGINSWITH %@", "Call 911", "Call Poison Control")).firstMatch.exists)
        keep(app.screenshot(), "Emergencies, top, region GB")
    }

    /// The card is on the screen before anything is scrolled, and so are the numbers on
    /// the next one. From its list, one tap leads to a topic's lines, and the lines down to
    /// the last can be reached. The numbers are only looked at: a tap would ask to dial.
    private func open(size: String, name: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-seed-demo", "-seed-days", "20", "-tab", "guide", "-UIPreferredContentSizeCategoryName", size, "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.scrollViews["guide-stage-picker"].waitForExistence(timeout: 20))
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "When to call 911")).firstMatch
        XCTAssertTrue(card.isHittable, "no scrolling to find it")
        tap(card, in: app) { app.navigationBars["Emergencies"].exists }
        keep(app.screenshot(), "Emergencies, top, \(name)")
        let number = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Call 911")).firstMatch
        XCTAssertTrue(number.exists && number.isHittable, "before anything there is to read")
        let burn = app.buttons.matching(NSPredicate(format: "label == %@", "A burn")).firstMatch
        scroll(to: burn, in: app)
        keep(app.screenshot(), "Emergencies, the list, \(name)")
        let deep = app.staticTexts.matching(NSPredicate(format: "label == %@", "The burn is deep or large.")).firstMatch
        tap(burn, in: app) { deep.isHittable }
        keep(app.screenshot(), "Emergencies, a burn, \(name)")
        let list = app.staticTexts.matching(NSPredicate(format: "label == %@", "What's happening?")).firstMatch
        for _ in 0..<60 where !list.isHittable { app.swipeDown(velocity: .fast) }
        for label in ["Call Poison Control: 1-800-222-1222", "Her vomit is green.", "Have the package in your hand when you call.", "She's bleeding and you can't stop it."] {
            scroll(to: app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch, in: app)
            keep(app.screenshot(), "Emergencies, \(label.prefix(24)), \(name)")
        }
    }
}
