import XCTest

extension XCTestCase {
    func scroll(to element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        // Where it was after each swipe tells one that was never on the screen
        // from one that was there and couldn't be tapped.
        var seen: [Int] = []
        for _ in 0..<40 {
            if element.exists {
                let frame = element.frame, middle = frame.midY, bar = app.navigationBars.firstMatch
                seen.append(Int(middle))
                // iOS calls one under the title bar hittable too, but the bar gets the tap.
                // A whole swipe back could put it under the tabs, so only a little.
                if bar.exists, !frame.isEmpty, middle < bar.frame.maxY {
                    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
                    start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 120)), withVelocity: .slow, thenHoldForDuration: 0.2)
                    continue
                }
                if element.isHittable { return }
            }
            app.swipeUp(velocity: .slow)
        }
        XCTFail("never reached \(element); its middle was at \(seen) on a screen \(Int(app.frame.height)) tall", file: file, line: line)
    }

    /// Waits until one that has just appeared is where it is going to stay. A menu's items
    /// exist while it still opens, and on a slow Mac a tap on one got lost. It needn't be in
    /// sight: in the largest text a menu is longer than its room, and the tap scrolls it.
    func waitUntilStill(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        var last = CGRect.null
        let giveUp = Date.now.addingTimeInterval(30)
        while Date.now < giveUp {
            let now = element.exists ? element.frame : .null
            if !now.isEmpty, now == last { return }
            last = now
            RunLoop.current.run(until: .now.addingTimeInterval(1))
        }
        XCTFail("\(element) never stood still", file: file, line: line)
    }

    /// Taps, and waits for what the tap is for.
    ///
    /// Some two minutes after the simulator starts, iOS draws its wallpapers and
    /// everything stalls for up to a minute: finding a button takes 10 to 28
    /// seconds, not 0.1. A tap then gets lost, or arrives as a long press. Only one
    /// that took this long is made again. Otherwise a single tap has to do.
    func tap(_ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line, until isDone: () -> Bool) {
        for attempt in 1...2 {
            let started = Date.now
            element.tap()
            let took = Date.now.timeIntervalSince(started)
            let giveUp = Date.now.addingTimeInterval(30)
            repeat {
                if isDone() { return }
                RunLoop.current.run(until: .now.addingTimeInterval(0.5))
            } while Date.now < giveUp
            print("A tap that took \(took) seconds did nothing. On screen:\n\(app.debugDescription)")
            guard took > 5, attempt == 1, element.exists, element.isHittable else { break }
        }
        XCTFail("tapped \(element), and nothing came of it", file: file, line: line)
    }

    /// Types over the number in a field that already has the keyboard.
    func replace(_ field: XCUIElement, with number: String, file: StaticString = #filePath, line: UInt = #line) {
        // Behind the last digit, which is where deleting has to start.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        let old = (field.value as? String ?? "").count
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old) + number)
        XCTAssertEqual(field.value as? String, number, file: file, line: line)
    }

    /// iOS asks, not Mina, and on a phone that had 1.1.1's alarm it did so long ago.
    func allowAlarms(_ picture: String) {
        let alarms = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        guard alarms.waitForExistence(timeout: 15) else { return }
        keep(XCUIScreen.main.screenshot(), picture)
        let allow = alarms.buttons["Allow"]
        (allow.exists ? allow : alarms.buttons.element(boundBy: alarms.buttons.count - 1)).tap()
    }

    func keep(_ screenshot: XCUIScreenshot, _ name: String) {
        let image = XCTAttachment(screenshot: screenshot)
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
