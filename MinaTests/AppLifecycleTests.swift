import UIKit
import XCTest
@testable import Mina

final class AppLifecycleTests: XCTestCase {
    /// iOS hands over the invite through one of two callbacks, depending on
    /// whether the link launched the app. UIKit finds them by selector, so a
    /// missing or misspelt one compiles and the share link silently does nothing.
    @MainActor
    func testShareLinkIsReceivedWhetherOrNotTheAppWasRunning() {
        let delegate = SceneDelegate()
        XCTAssertTrue(delegate.responds(to: NSSelectorFromString("scene:willConnectToSession:options:")), "the link launched the app")
        XCTAssertTrue(delegate.responds(to: NSSelectorFromString("windowScene:userDidAcceptCloudKitShareWithMetadata:")), "the app was already open")
    }

    /// The app is running while its tests do, with an empty log of its own. That
    /// once cleared a twin's stopped alarm in the middle of her test.
    func testTheRunningAppLeavesTheAlarmsOfATestAlone() async {
        defer { FeedAlarmSlot.known = [] }
        FeedAlarmSlot.known = ["a-baby-in-a-test"]
        FeedAlerts.refresh()
        await FeedAlerts.settle()
        XCTAssertEqual(FeedAlarmSlot.known, ["a-baby-in-a-test"])
    }
}
