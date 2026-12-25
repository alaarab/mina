import XCTest

/// The first open after the update from 1.1.1. Every family has it once, on two phones,
/// with the only log there is. Mina starts on what 1.1.1 leaves behind (`Phone111`):
/// a feed an hour ago, a nap going on, an alarm, all her goals, and a diaper that both
/// parents wrote down.
final class UpdateFrom111UITests: XCTestCase {
    func testTheUpdateAsksNothingAndKeepsWhatWasSet() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-fresh-install", "-update-from-1.1.1", "-appearance", "light", "-AppleLocale", "en_US"]
        // The console then has every question to the log: what a launch asks twice, and for how long.
        app.launchArguments += ["-com.apple.CoreData.SQLDebug", "1"]
        // Somewhere it is past two in the afternoon now: enough of a day to count, and no
        // night, when Mina asks nothing anyway.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let ahead = 14 - calendar.component(.hour, from: .now)
        app.launchEnvironment["TZ"] = ahead == 0 ? "Etc/GMT" : "Etc/GMT\(ahead > 0 ? "-" : "+")\(abs(ahead))"
        app.launch()
        guard app.navigationBars["Ada"].waitForExistence(timeout: 60) else { return XCTFail("her log isn't there:\n\(app.debugDescription)") }
        // iOS asks, not Mina, and on a phone that had 1.1.1's alarm it did so long ago.
        let alarms = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        if alarms.waitForExistence(timeout: 15) {
            keep(XCUIScreen.main.screenshot(), "Update, iOS asks about alarms")
            let allow = alarms.buttons["Allow"]
            (allow.exists ? allow : alarms.buttons.element(boundBy: alarms.buttons.count - 1)).tap()
        }

        func first(_ format: String, _ words: String...) -> XCUIElement {
            app.descendants(matching: .any).matching(NSPredicate(format: format, argumentArray: words)).firstMatch
        }
        func check(_ element: XCUIElement, _ what: String, line: UInt = #line) {
            XCTAssertTrue(element.waitForExistence(timeout: 15), what, line: line)
        }

        // What she ate last, and when the alarm rings: two and a half hours later.
        let fed = first("label BEGINSWITH %@ AND label CONTAINS %@", "Fed 1 hour", "Bottle, 3.5 ounces"), next = first("label BEGINSWITH %@", "Alarm at ")
        check(fed, "the last feed")
        check(next, "the next alarm")
        keep(app.screenshot(), "Update, first open")
        func minutes(_ element: XCUIElement) throws -> Int {
            let label = element.label, time = try XCTUnwrap(label.range(of: #"\d{1,2}:\d{2}"#, options: .regularExpression).map { label[$0] }, label)
            let parts = time.split(separator: ":").compactMap { Int($0) }
            return parts[0] % 12 * 60 + parts[1]
        }
        XCTAssertEqual((try minutes(next) - minutes(fed) + 720) % 720, 150, "\(fed.label); \(next.label)")

        // Her day so far, and the goals that are the parents' own.
        for words in ["Feeds, 5, 11.5 ounces, 2 nursed", "Diapers, 4, 4 wet, 1 dirty"] { check(first("label == %@", words), words) }
        check(first("label BEGINSWITH %@ AND label ENDSWITH %@", "Sleep, 2 hours", "2 stretches"), "the night and the nap that goes on")

        // One line about the new version, and nothing that wants an answer.
        check(app.buttons["whats-new"], "What's New")
        XCTAssertFalse(app.buttons["duplicate-question"].exists, "it waits for another visit")
        for question in ["Mina can wake you for the next feed", "End her sleep from the Lock Screen", "Dismiss, she did sleep that long", "Not now"] {
            XCTAssertFalse(first("label == %@", question).exists, question)
        }
        XCTAssertEqual(app.textFields.count, 0, "nobody is asked for a name")
        XCTAssertEqual(app.alerts.count + app.sheets.count, 0, app.debugDescription)
        let feeds = first("label BEGINSWITH %@", "Feeds, 5 of 9")
        scroll(to: feeds, in: app)
        check(first("label CONTAINS %@", "24 ounces goal"), "her own goal for milk")
        keep(app.screenshot(), "Update, her goals")

        // What was set is still set, and what was off is off.
        app.tabBars.buttons["Settings"].tap()
        for (name, isOn) in [("Feed alarm (rings through silent)", "1"), ("Sunday evening digest", "0")] {
            scroll(to: app.switches[name], in: app)
            XCTAssertEqual(app.switches[name].value as? String, isOn, name)
        }
        keep(app.screenshot(), "Update, Settings")
        scroll(to: first("label == %@", "Shifts, 2"), in: app)
        scroll(to: first("label == %@", "Daily goals, Custom"), in: app)
        let nursing = app.switches["Nursing timer on the Lock Screen"]
        scroll(to: nursing, in: app)
        XCTAssertEqual(nursing.value as? String, "0", "turned off on 1.1.1")
        keep(app.screenshot(), "Update, more of Settings")

        // The next visit by day has room for one question.
        app.tabBars.buttons["Today"].tap()
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.state == .runningBackgroundSuspended)
        app.activate()
        let both = app.buttons.matching(identifier: "duplicate-question")
        XCTAssertTrue(both.firstMatch.waitForExistence(timeout: 30), "whether both logged the same diaper")
        scroll(to: both.firstMatch, in: app)
        keep(app.screenshot(), "Update, the first question")
        XCTAssertEqual(both.count, 1, "the bottle both logged the day before waits for another visit")
        XCTAssertFalse(first("label == %@", "End her sleep from the Lock Screen").exists)
        XCTAssertEqual(app.alerts.count, 0)
    }
}
