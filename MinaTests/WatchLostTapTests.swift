import XCTest
@testable import Mina

/// watchOS can give up on a tap in the watch's queue. The watch had said "Saved".
final class WatchLostTapTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    func testATapThatWatchOSGaveUpOnIsStillTheSameTap() throws {
        let tap: [String: Any] = ["action": "bottle", "babyID": UUID().uuidString, "id": UUID().uuidString, "at": now.addingTimeInterval(-3600).timeIntervalSince1970, "ml": 120.0]
        let first = try XCTUnwrap(WatchTap(tap, now: now))
        let again = try XCTUnwrap(WatchPhone.again(tap)), third = try XCTUnwrap(WatchPhone.again(again))
        XCTAssertEqual(WatchTap(again, now: now), first)
        XCTAssertEqual(WatchTap(third, now: now), first)
        // Should two of them get to the phone after all, it keeps one, and none once that is logged.
        XCTAssertEqual(WatchTap.waiting([tap, again, third], handled: [], now: now).count, 1)
        XCTAssertEqual(WatchTap.waiting([again], handled: [try XCTUnwrap(first.id).uuidString], now: now).count, 0)
    }

    func testItIsNotQueuedForEver() {
        var tap: [String: Any]? = ["action": "pee"], times = 0
        while let queued = tap, times < 100 { times += 1; tap = WatchPhone.again(queued) }
        XCTAssertEqual(times, 5)
    }
}
