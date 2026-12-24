import XCTest

final class EmergenciesUITests: XCTestCase {
    func testEmergencies() { open(size: "UICTContentSizeCategoryL", name: "default text") }
    func testEmergenciesAtAccessibilityTextSize() { open(size: "UICTContentSizeCategoryAccessibilityXXXL", name: "accessibility XXXL") }

    /// The card is on the screen before anything is scrolled, and the lines down
    /// to the last can be reached. The numbers are only looked at: a tap would ask to dial.
    private func open(size: String, name: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-seed-demo", "-seed-days", "20", "-tab", "guide", "-UIPreferredContentSizeCategoryName", size]
        app.launch()
        XCTAssertTrue(app.scrollViews["guide-stage-picker"].waitForExistence(timeout: 20))
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "When to call 911")).firstMatch
        XCTAssertTrue(card.isHittable, "no scrolling to find it")
        tap(card, in: app) { app.navigationBars["Emergencies"].exists }
        keep(app.screenshot(), "Emergencies, top, \(name)")
        for label in ["Call 911", "Call Poison Control: 1-800-222-1222", "Call 911 if she has a seizure.", "Don't make her vomit. Don't give her syrup of ipecac.", "When to get help at her age"] {
            scroll(to: app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch, in: app)
            keep(app.screenshot(), "Emergencies, \(label.prefix(24)), \(name)")
        }
    }
}
