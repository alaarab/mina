import XCTest

final class ScreensUITests: XCTestCase {
    override func tearDown() {
        XCUIDevice.shared.appearance = .light
        super.tearDown()
    }

    /// Pictures of every tab, light and dark, for somebody to look at: nobody
    /// who works on Mina without a Mac sees it any other way. They are in the
    /// results the run uploads.
    func testEveryTabHasItsPicture() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-seed-demo", "-seed-days", "20"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Today"].waitForExistence(timeout: 30))

        for name in ["Today", "Calendar", "Trends", "Guide", "Settings"] {
            let tab = app.tabBars.buttons[name]
            if name != "Today" { tap(tab, in: app) { tab.isSelected || app.navigationBars[name].exists } }
            picture(of: app, "\(name), top", in: [.light, .dark])
            app.swipeUp()
            picture(of: app, "\(name), further down", in: [.dark, .light])
        }
    }

    private func picture(of app: XCUIApplication, _ name: String, in appearances: [XCUIDevice.Appearance]) {
        for appearance in appearances {
            if XCUIDevice.shared.appearance != appearance { XCUIDevice.shared.appearance = appearance }
            // The change fades in, and so do the charts.
            RunLoop.current.run(until: .now.addingTimeInterval(1))
            keep(app.screenshot(), "\(name), \(appearance == .dark ? "dark" : "light")")
        }
    }
}
