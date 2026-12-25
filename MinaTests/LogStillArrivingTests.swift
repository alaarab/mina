import XCTest
@testable import Mina

/// Signing out of iCloud takes a parent's own log off the phone, and signing in
/// again brings it back in pieces, into the file that was there before. Mina
/// went by a new file alone, so half a log passed for all of it.
final class LogStillArrivingTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)

    override func setUp() { tearDown() }
    override func tearDown() {
        OwnLog.latest = nil
        Prefs.defaults.removeObject(forKey: Prefs.ownLogArrivingKey)
    }

    /// A merge would then move the half that is here and delete the log.
    func testOpenedAgainBetweenTwoPiecesItIsNotAllHere() {
        OwnLog.imported(until: nil, intoEmptyLog: true, at: start)
        OwnLog.imported(until: start + 2, at: start + 2)
        XCTAssertFalse(OwnLog.isHere(at: start + 3))
        OwnLog.latest = nil   // Mina was closed there
        XCTAssertFalse(OwnLog.isHere(at: start + 600), "only the first piece is here")
        OwnLog.imported(until: nil, at: start + 601)
        OwnLog.imported(until: start + 640, at: start + 640)
        XCTAssertTrue(OwnLog.isHere(at: start + 660))
        OwnLog.latest = nil
        XCTAssertTrue(OwnLog.isHere(at: start + 700), "all of it came before Mina was closed")
    }

    /// A parent with only the partner's log has an empty one of their own.
    func testAnEmptyLogThatStaysEmptyIsAllHereToo() {
        OwnLog.imported(until: nil, intoEmptyLog: true, at: start)
        OwnLog.imported(until: start + 2, intoEmptyLog: true, at: start + 2)
        XCTAssertTrue(OwnLog.isHere(at: start + 20))
    }
}
