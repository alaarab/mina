import XCTest

final class NamesUITests: XCTestCase {
    /// Apple's own check for what VoiceOver would have no words for, on every tab, in
    /// the bottle sheet and in Ask with an answer. One launch, and it goes on past the
    /// first one it finds, so a run on a Mac tells all there is to tell.
    func testNothingIsWithoutAName() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-fresh-install", "-seed-demo", "-seed-days", "20", "-AppleLocale", "en_US", "-open", "bottle"]
        app.launch()
        XCTAssertTrue(app.textFields["Amount in ounces"].waitForExistence(timeout: 30))

        var nameless: [String] = []
        func look(at screen: String) throws {
            RunLoop.current.run(until: .now.addingTimeInterval(1))
            try app.performAccessibilityAudit(for: .sufficientElementDescription) { issue in
                nameless.append("\(screen): \(issue.compactDescription), \(issue.element.map { "\($0)" } ?? "no element")")
                return true   // Noted. Go on.
            }
        }

        try look(at: "Bottle")
        let cancel = app.buttons["Cancel"].firstMatch
        tap(cancel, in: app) { !cancel.exists }
        for name in ["Today", "Calendar", "Trends", "Guide", "Settings"] {
            let tab = app.tabBars.buttons[name]
            if name != "Today" { tap(tab, in: app) { tab.isSelected || app.navigationBars[name].exists } }
            try look(at: name)
        }

        tap(app.tabBars.buttons["Today"], in: app) { app.buttons["Ask"].firstMatch.isHittable }
        let question = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Question")).firstMatch
        tap(app.buttons["Ask"].firstMatch, in: app) { question.exists }
        question.tap()
        app.typeText("she has a stiff neck")
        // Where VoiceOver is taken: the top of the answer, above the number to call.
        let answer = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Answer, whom to call first")).firstMatch
        tap(app.buttons["Send question"], in: app) { answer.exists }
        try look(at: "Ask")
        XCTAssertEqual(nameless, [])
    }
}
