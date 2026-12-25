import XCTest

/// Pictures of what Mina has outside the app: the widgets, the Live Activities and the
/// words of the controls, which nobody without a Mac sees any other way. `-open widgets`
/// lays them out, and says of a picture what in it is cut off. One launch for all of them.
final class WidgetPicturesUITests: XCTestCase {
    func testEveryWidgetHasItsPictureAndNothingIsCutOff() {
        let app = XCUIApplication()
        app.launchArguments = ["-fresh-install", "-seed-demo", "-seed-empty", "-open", "widgets"]
        app.launch()
        let picture = app.staticTexts["picture"], cut = app.staticTexts["cut"], next = app.buttons["next"]
        XCTAssertTrue(picture.waitForExistence(timeout: 30))

        var taken: [String] = []
        while taken.count < 60 {
            let name = picture.label
            // Not again: without this a tap that got lost would go on for good.
            guard !taken.contains(name) else { XCTFail("stuck at \(name)"); break }
            taken.append(name)
            keep(app.screenshot(), "Widgets, \(name)")
            let tooLong = cut.exists ? cut.label : ""
            guard next.exists else {
                // The last page is there to show that this can find anything at all.
                XCTAssertEqual(tooLong, "one line: cut off; small letters: cut off; all lines: cut off; larger than its place: too large; light by day: can't be read")
                break
            }
            XCTAssertEqual(tooLong, "", "doesn't fit on \(name)")
            tap(next, in: app) { picture.label != name }
        }
        XCTAssertTrue(taken.last?.hasPrefix("\(taken.count) of \(taken.count) ") == true, "went through all: \(taken)")
        keepWhatIOSDraws()
    }

    /// The last page has started a nursing timer. How iOS shows it can't be asked, only
    /// looked at, and a Mac that is slow here must not fail the run. Without a card in the
    /// pictures, the lines "timer card:" in the app's console say why.
    private func keepWhatIOSDraws() {
        XCTExpectFailure("only for the pictures", options: .nonStrict()) {
            let phone = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            func point(_ x: Double, _ y: Double) -> XCUICoordinate { phone.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
            func picture(_ name: String, after seconds: Double = 1.5) {
                RunLoop.current.run(until: .now.addingTimeInterval(seconds))
                keep(XCUIScreen.main.screenshot(), "By iOS, \(name)")
            }
            // Notification Center has the card the Lock Screen has.
            func openNotificationCenter() {
                XCUIDevice.shared.press(.home)
                point(0.15, 0.001).press(forDuration: 0.1, thenDragTo: point(0.15, 0.9))
            }
            // Only while Mina is on screen does iOS let it start one.
            RunLoop.current.run(until: .now.addingTimeInterval(2))
            openNotificationCenter()
            picture("Lock Screen card")
            // Asked under the first one. Before anyone had answered, the island was an empty black shape.
            let allow = phone.buttons["Allow"]
            if allow.waitForExistence(timeout: 15) { allow.tap() }
            XCUIDevice.shared.press(.home)
            picture("Dynamic Island", after: 5)
            point(0.5, 0.035).press(forDuration: 1.2)
            picture("Dynamic Island, opened", after: 3)
            // Only now: for some seconds after "Allow" there was no card, and an empty island.
            openNotificationCenter()
            picture("Lock Screen card, allowed")
            XCUIDevice.shared.press(.home)
        }
    }
}
