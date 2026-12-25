import XCTest

final class GermanPhoneUITests: XCTestCase {
    private let app = XCUIApplication()

    /// A comma on the decimal pad, milliliters, kilograms and °C, and 24-hour
    /// time. The pictures are for the weeks that begin on Monday and for the rest.
    func testAPhoneInGermany() {
        continueAfterFailure = false
        // On a log of its own, or the units would be the ones the last test left.
        app.launchArguments = ["-fresh-install", "-seed-demo", "-seed-days", "20", "-appearance", "light", "-AppleLanguages", "(de-DE)", "-AppleLocale", "de_DE"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Mina"].waitForExistence(timeout: 30))
        keep(app.screenshot(), "Germany, Today")

        // Below the screen, where the list has nothing yet until it is scrolled.
        let bottle = app.buttons["quick-log-bottle"]
        scroll(to: bottle, in: app)
        type("87,5", in: "Amount in milliliters", openedBy: bottle, saveWith: "Save bottle")
        for (kind, field, number) in [("Temperature", "Reading in degrees Celsius", "37,4"), ("Growth", "Weight in kilograms", "4,35")] {
            let more = app.buttons["quick-log-more"], item = app.buttons[kind]
            scroll(to: more, in: app)
            tap(more, in: app) { item.exists }
            type(number, in: field, openedBy: item, saveWith: "Save")
        }

        // Newest first, so from the top of the list down.
        check("4.35 kg", editor: "Edit growth", field: "Weight in kilograms", shows: "4.35")
        keep(app.screenshot(), "Germany, what was typed")
        check("Temperature, 37.4 °C", editor: "Edit temperature", field: "Reading in degrees Celsius", shows: "37.4")
        check("Bottle, 88 milliliters", editor: "Edit bottle", field: "Amount in milliliters", shows: "87.5")

        for (name, landmark) in [("Calendar", app.buttons["Previous month"]), ("Trends", app.buttons["Report for the pediatrician"]),
                                 ("Guide", app.scrollViews["guide-stage-picker"]), ("Settings", app.navigationBars["Settings"])] {
            tap(app.tabBars.buttons[name], in: app) { landmark.exists }
            keep(app.screenshot(), "Germany, \(name)")
        }
        let dim = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Dim mode uses")).firstMatch
        scroll(to: dim, in: app)
        XCTAssertTrue(dim.label.contains("from 22:00 to 06:00"), dim.label)
    }

    /// Opens a sheet, types over the number in its field, and saves.
    private func type(_ number: String, in name: String, openedBy button: XCUIElement, saveWith title: String) {
        let field = app.textFields[name], save = app.buttons[title]
        tap(button, in: app) { field.exists }
        // Both come up once the field can be typed in. With a keyboard of the
        // Mac's connected there is only the Done button.
        tap(field, in: app) { app.buttons["Done"].exists || app.keyboards.firstMatch.exists }
        // Behind the last digit, which is where deleting has to start.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        let old = (field.value as? String ?? "").count
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old) + number)
        XCTAssertEqual(field.value as? String, number)
        keep(app.screenshot(), "Germany, \(name.lowercased())")
        // The bottle's button is at the bottom of its sheet, where the keyboard is.
        if !save.isHittable { app.buttons["Done"].firstMatch.tap() }
        tap(save, in: app) { !save.exists }
    }

    private func check(_ title: String, editor: String, field: String, shows number: String) {
        let row = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        scroll(to: row, in: app)
        XCTAssertNotNil(row.label.range(of: #", \d?\d:\d\d$"#, options: .regularExpression), "\(row.label) has no 24-hour time")
        let isOpen = app.navigationBars[editor]
        tap(row, in: app) { isOpen.exists }
        XCTAssertEqual(app.textFields[field].value as? String, number)
        tap(app.buttons["Cancel"], in: app) { !isOpen.exists }
    }
}
