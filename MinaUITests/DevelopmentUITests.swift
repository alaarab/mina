import XCTest

final class DevelopmentUITests: XCTestCase {
    func testLearningAndPlay() throws {
        try openTickAndRead(size: "UICTContentSizeCategoryL", name: "default text", milestone: "Looks at your face")
    }

    func testLearningAndPlayAtAccessibilityTextSize() throws {
        try openTickAndRead(size: "UICTContentSizeCategoryAccessibilityXXXL", name: "accessibility XXXL", milestone: "Reacts to loud sounds")
    }

    /// Opens the screen from the Guide, logs a milestone and reads a research note.
    /// The log outlives the test, so each run ticks its own milestone, once.
    private func openTickAndRead(size: String, name: String, milestone title: String) throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-seed-demo", "-seed-days", "20", "-tab", "guide", "-UIPreferredContentSizeCategoryName", size]
        app.launch()

        let card = button(containing: "Learning & play", in: app)
        XCTAssertTrue(app.scrollViews["guide-stage-picker"].waitForExistence(timeout: 8))
        scroll(to: card, in: app)
        card.tap()

        let age = app.buttons["development-2"]
        XCTAssertTrue(age.waitForExistence(timeout: 5))
        XCTAssertTrue(age.isSelected, "a newborn's screen opens on 2 months")
        keep(app.screenshot(), "Learning & play, ways to help, \(name)")

        let milestone = app.buttons[title]
        scroll(to: milestone, in: app)
        XCTAssertGreaterThanOrEqual(milestone.frame.height, 44)
        if milestone.value as? String == "not yet" { milestone.tap() }
        let done = expectation(for: NSPredicate(format: "value BEGINSWITH %@", "done"), evaluatedWith: milestone)
        wait(for: [done], timeout: 5)
        keep(app.screenshot(), "Learning & play, a milestone, \(name)")

        let note = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Tummy time builds strength")).firstMatch
        scroll(to: note, in: app)
        note.tap()
        let howSure = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "How sure is this?")).firstMatch
        XCTAssertTrue(howSure.waitForExistence(timeout: 3))
        keep(app.screenshot(), "Learning & play, a research note, \(name)")
    }

    // MARK: Helpers

    private func button(containing text: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func scroll(to element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        // Where it was after each swipe tells one that was never on the screen
        // from one that was there and couldn't be tapped.
        var seen: [Int] = []
        for _ in 0..<40 {
            if element.exists {
                if element.isHittable { return }
                seen.append(Int(element.frame.midY))
            }
            app.swipeUp(velocity: .slow)
        }
        XCTFail("never reached \(element); its middle was at \(seen) on a screen \(Int(app.frame.height)) tall", file: file, line: line)
    }

    private func keep(_ screenshot: XCUIScreenshot, _ name: String) {
        let image = XCTAttachment(screenshot: screenshot)
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
