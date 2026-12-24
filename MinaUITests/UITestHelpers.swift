import XCTest

extension XCTestCase {
    func scroll(to element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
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

    func keep(_ screenshot: XCUIScreenshot, _ name: String) {
        let image = XCTAttachment(screenshot: screenshot)
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
