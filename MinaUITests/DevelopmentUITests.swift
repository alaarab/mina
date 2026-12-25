import XCTest

final class DevelopmentUITests: XCTestCase {
    func testLearningAndPlay() throws {
        let milestone = "Looks at your face"
        let app = try openTickAndRead(size: "UICTContentSizeCategoryL", name: "default text", milestone: milestone)

        // The card under it in the Guide has what was just ticked.
        app.navigationBars["Learning & play"].buttons.firstMatch.tap()
        let card = button(containing: "with how old she was", in: app)
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        scroll(to: card, in: app)
        tap(card, in: app) { app.navigationBars["Moments"].exists }
        let moment = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", milestone)).firstMatch
        XCTAssertTrue(moment.waitForExistence(timeout: 10), "what she did today, on top")
        keep(app.screenshot(), "Moments, from the Guide")
    }

    func testLearningAndPlayAtAccessibilityTextSize() throws {
        try openTickAndRead(size: "UICTContentSizeCategoryAccessibilityXXXL", name: "accessibility XXXL", milestone: "Reacts to loud sounds")
    }

    /// Opens the screen from the Guide, logs a milestone and reads a research note.
    /// The log outlives the test, so each run ticks its own milestone, once.
    @discardableResult
    private func openTickAndRead(size: String, name: String, milestone title: String) throws -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-seed-demo", "-seed-days", "20", "-tab", "guide", "-UIPreferredContentSizeCategoryName", size]
        app.launch()

        let card = button(containing: "Learning & play", in: app)
        XCTAssertTrue(app.scrollViews["guide-stage-picker"].waitForExistence(timeout: 20))
        scroll(to: card, in: app)
        let age = app.buttons["development-2"]
        tap(card, in: app) { age.exists }
        XCTAssertTrue(age.isSelected, "a newborn's screen opens on 2 months")
        keep(app.screenshot(), "Learning & play, ways to help, \(name)")

        let milestone = app.buttons[title]
        scroll(to: milestone, in: app)
        XCTAssertGreaterThanOrEqual(milestone.frame.height, 44)
        func isDone() -> Bool { (milestone.value as? String)?.hasPrefix("done") == true }
        if !isDone() { tap(milestone, in: app, until: isDone) }
        keep(app.screenshot(), "Learning & play, a milestone, \(name)")

        let note = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Tummy time builds strength")).firstMatch
        scroll(to: note, in: app)
        let howSure = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "How sure is this?")).firstMatch
        tap(note, in: app) { howSure.exists }
        keep(app.screenshot(), "Learning & play, a research note, \(name)")
        return app
    }

    // MARK: Helpers

    private func button(containing text: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }
}
