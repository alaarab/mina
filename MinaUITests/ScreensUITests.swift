import XCTest

final class ScreensUITests: XCTestCase {
    /// Pictures of every tab, by day and at night, for somebody to look at:
    /// nobody who works on Mina without a Mac sees it any other way. They are in
    /// the results the run uploads.
    func testEveryTabHasItsPicture() {
        continueAfterFailure = false
        // Mina's own switch: `XCUIDevice.appearance` does nothing under xcodebuild.
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-seed-demo", "-seed-days", "20", "-appearance", appearance]
            app.launch()
            XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout: 30))

            for name in ["Today", "Calendar", "Trends", "Guide", "Settings"] {
                let tab = app.tabBars.buttons[name]
                if name != "Today" { tap(tab, in: app) { tab.isSelected || app.navigationBars[name].exists } }
                // The charts fade in.
                RunLoop.current.run(until: .now.addingTimeInterval(1))
                keep(app.screenshot(), "\(name), top, \(appearance)")
                app.swipeUp()
                RunLoop.current.run(until: .now.addingTimeInterval(1))
                keep(app.screenshot(), "\(name), further down, \(appearance)")
            }
        }
    }
}
