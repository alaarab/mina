import XCTest
@testable import Mina

final class WatchTapTests: XCTestCase {
    private let baby = UUID()
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    private func message(_ extra: [String: Any] = [:]) -> [String: Any] {
        ["action": "bottle", "babyID": baby.uuidString].merging(extra) { _, new in new }
    }

    func testAQueuedTapKeepsItsOwnTimeIDAndAmount() throws {
        let id = UUID()
        let tapped = now.addingTimeInterval(-40 * 60)
        let tap = try XCTUnwrap(WatchTap(message(["id": id.uuidString, "at": tapped.timeIntervalSince1970, "ml": 118.294]), now: now))
        XCTAssertEqual(tap.at, tapped)
        XCTAssertEqual(tap.id, id)
        XCTAssertEqual(tap.babyID, baby)
        XCTAssertEqual(tap.milliliters, 118.294)
    }

    func testAClockAheadOfThePhoneNeverLogsTheFuture() throws {
        XCTAssertEqual(try XCTUnwrap(WatchTap(message(["at": now.timeIntervalSince1970 + 90]), now: now)).at, now)
    }

    func testTheOldWatchAppsMessageStillWorks() throws {
        let tap = try XCTUnwrap(WatchTap(message(), now: now))
        XCTAssertEqual(tap.at, now)
        XCTAssertNil(tap.id)
        XCTAssertNil(tap.milliliters)
        XCTAssertNil(WatchTap(["action": "bottle", "babyID": ""], now: now), "no baby chosen")
        XCTAssertNil(WatchTap(["babyID": baby.uuidString], now: now))
    }

    func testALateAsleepTapKnowsTheNapThePartnerLogged() {
        let after = { (minutes: Double) in self.now.addingTimeInterval(minutes * 60) }
        XCTAssertTrue(WatchTap.isSameNap(tappedAt: now, napStart: after(3), napEnd: nil), "still running")
        XCTAssertFalse(WatchTap.isSameNap(tappedAt: now, napStart: after(90), napEnd: nil), "the nap after, still running")
        XCTAssertTrue(WatchTap.isSameNap(tappedAt: now, napStart: after(3), napEnd: after(90)), "logged a little later, already over")
        XCTAssertTrue(WatchTap.isSameNap(tappedAt: now, napStart: after(-10), napEnd: after(60)))
        XCTAssertFalse(WatchTap.isSameNap(tappedAt: now, napStart: after(-90), napEnd: after(-5)), "the nap before")
        XCTAssertFalse(WatchTap.isSameNap(tappedAt: now, napStart: after(120), napEnd: after(180)), "the nap after")
    }

    func testOnlyTheLatestTapsAreRemembered() {
        var handled: [String] = []
        let ids = (0..<60).map { _ in UUID() }
        for id in ids { handled = WatchTap.remembering(id, in: handled) }
        XCTAssertEqual(handled.count, 50)
        XCTAssertEqual(handled.last, ids.last?.uuidString)
        XCTAssertFalse(handled.contains(ids[0].uuidString))
    }
}
