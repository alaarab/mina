import XCTest

/// What a parent with a baby on the other arm needs is where the thumb is, and
/// nothing is behind it. Few launches, to save the Mac's time.
final class OneHandUITests: XCTestCase {
    /// 20 days old, when a fever has a line under it that says whom to call.
    private let advice = NSPredicate(format: "label CONTAINS %@", "call right away, day or night")

    func testSaveIsAtTheBottomAndCoversNoWarning() {
        let app = launch(size: "UICTContentSizeCategoryL")
        let save = typeAFever(in: app)
        let line = app.descendants(matching: .any).matching(advice).firstMatch, bar = app.navigationBars["Temperature"]
        XCTAssertTrue(line.waitForExistence(timeout: 10))
        wait("the line is between the title and Save") { line.frame.minY >= bar.frame.maxY && line.frame.maxY <= save.frame.minY }
        XCTAssertGreaterThan(save.frame.width, app.frame.width * 0.75)
        XCTAssertLessThan(save.frame.height, 70, "its own frame, whose middle is where Switch Control taps")
        keep(app.screenshot(), "Save, a fever, keyboard")
        app.buttons["Done"].firstMatch.tap()
        wait("without the keyboard Save goes down") { save.frame.minY > app.frame.height * 0.75 }
        XCTAssertLessThanOrEqual(line.frame.maxY, save.frame.minY)
        keep(app.screenshot(), "Save, a fever")
        tap(save, in: app) { !save.exists }

        // Logged 30 minutes late: from the bar, without looking for it in the list.
        let diaper = app.buttons["quick-log-diaper"], wet = app.buttons["Wet"], edit = app.buttons["Edit"].firstMatch
        app.swipeDown()
        app.swipeDown()
        scroll(to: diaper, in: app)
        tap(diaper, in: app) { wet.exists }
        tap(wet, in: app) { edit.exists }
        keep(app.screenshot(), "Undo and Edit")
        let editor = app.navigationBars["Edit diaper"], changes = app.buttons["Save changes"]
        tap(edit, in: app) { editor.exists }
        XCTAssertTrue(changes.waitForExistence(timeout: 10) && changes.isHittable)
        XCTAssertGreaterThan(changes.frame.minY, app.frame.height * 0.75)
        XCTAssertFalse(app.buttons["5 minutes later"].isEnabled, "it is now")
        app.buttons["30 minutes earlier"].tap()
        wait("30 minutes ago can be moved") { app.buttons["5 minutes later"].isEnabled }
        keep(app.screenshot(), "The editor")
        tap(changes, in: app) { !editor.exists }

        // The note is the last thing in a bottle, so what its words bring up starts out behind Save.
        let bottle = app.buttons["quick-log-bottle"], milk = app.buttons["Save bottle"], note = app.textFields["Note (optional)"]
        tap(bottle, in: app) { note.exists }
        XCTAssertEqual(app.buttons["30 minutes earlier"].frame.height, app.buttons["5 minutes earlier"].frame.height, accuracy: 1, "its words are on one line")
        tap(note, in: app) { app.buttons["Done"].exists || app.keyboards.firstMatch.exists }
        note.typeText("white poop")
        let color = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "meconium")).firstMatch
        XCTAssertTrue(color.waitForExistence(timeout: 10))
        wait("the line about the color is clear of Save") { color.frame.maxY <= milk.frame.minY }
        keep(app.screenshot(), "Save, a note's line, keyboard")

        // Cancel is the other thing at hand, and took the note with it.
        let cancel = app.buttons["Cancel"].firstMatch, keepOn = app.buttons["Keep editing"].firstMatch
        tap(cancel, in: app) { keepOn.exists }
        keep(app.screenshot(), "Cancel asks")
        tap(keepOn, in: app) { !keepOn.exists }
        XCTAssertEqual(note.value as? String, "white poop")
        tap(cancel, in: app) { keepOn.exists }
        tap(app.buttons["Discard"].firstMatch, in: app) { !milk.exists }
        tap(bottle, in: app) { milk.exists }
        tap(cancel, in: app) { !milk.exists }
    }

    /// The warning alone is taller than what the keyboard leaves of a small phone.
    func testSaveAtAccessibilityTextSize() {
        let app = launch(size: "UICTContentSizeCategoryAccessibilityXXXL")
        let save = typeAFever(in: app)
        XCTAssertLessThan(save.frame.height, app.frame.height / 6, "one line in every size")
        keep(app.screenshot(), "Save, a fever, keyboard, accessibility XXXL")
        app.buttons["Done"].firstMatch.tap()
        let line = app.descendants(matching: .any).matching(advice).firstMatch
        for _ in 0..<8 where !(line.exists && line.frame.maxY <= save.frame.minY) { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(line.exists && line.frame.maxY <= save.frame.minY, "all of it can be scrolled clear of Save")
        keep(app.screenshot(), "Save, a fever, accessibility XXXL")
        tap(save, in: app) { !save.exists }
    }

    /// The vitamin D the day after a fever, when the last medicine was Tylenol.
    func testVitaminDAfterTylenol() {
        let app = launch(size: "UICTContentSizeCategoryL")
        let name = app.textFields["Name"], save = app.buttons["Save medicine"]
        open("Medicine", in: app) { name.exists }
        XCTAssertEqual(name.value as? String, "Vitamin D", "the only one she gets")
        tap(name, in: app) { app.buttons["Done"].exists || app.keyboards.firstMatch.exists }
        replace(name, with: "Tylenol")
        tap(save, in: app) { !save.exists }

        open("Medicine", in: app) { name.exists }
        let given = { (name: String) in app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(name), logged")).firstMatch }
        let vitamin = given("Vitamin D")
        XCTAssertTrue(vitamin.waitForExistence(timeout: 10) && given("Tylenol").exists)
        XCTAssertFalse(save.isEnabled, "no name is filled in")
        keep(app.screenshot(), "Which medicine?")
        tap(vitamin, in: app) { save.isEnabled }
        XCTAssertEqual(name.value as? String, "Vitamin D")
        keep(app.screenshot(), "Which medicine? Vitamin D")
        tap(save, in: app) { !save.exists }
    }

    // MARK: Steps

    private func open(_ kind: String, in app: XCUIApplication, until isDone: () -> Bool) {
        let more = app.buttons["quick-log-more"], item = app.buttons[kind]
        scroll(to: more, in: app)
        tap(more, in: app) { item.exists }
        waitUntilStill(item)
        tap(item, in: app, until: isDone)
    }

    private func launch(size: String) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-fresh-install", "-seed-demo", "-seed-days", "20", "-UIPreferredContentSizeCategoryName", size, "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Mina"].waitForExistence(timeout: 30))
        return app
    }

    /// 100.6°F in a new temperature. Save is there before the keyboard, and on top of it after.
    private func typeAFever(in app: XCUIApplication) -> XCUIElement {
        let save = app.buttons["Save temperature"], field = app.textFields["Reading in degrees Fahrenheit"]
        open("Temperature", in: app) { field.exists }
        XCTAssertFalse(save.isEnabled, "nothing measured yet")
        wait("Save is at the bottom from the start") { save.isHittable && save.frame.minY > app.frame.height * 0.7 }
        tap(field, in: app) { app.buttons["Done"].exists || app.keyboards.firstMatch.exists }
        replace(field, with: "100.6")
        XCTAssertTrue(save.isHittable, "with the keyboard up")
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists { XCTAssertLessThanOrEqual(save.frame.maxY, keyboard.frame.minY) }
        return save
    }

    private func wait(_ what: String, file: StaticString = #filePath, line: UInt = #line, until isTrue: () -> Bool) {
        let giveUp = Date.now.addingTimeInterval(15)
        while !isTrue() {
            guard Date.now < giveUp else { return XCTFail(what, file: file, line: line) }
            RunLoop.current.run(until: .now.addingTimeInterval(0.3))
        }
    }
}
