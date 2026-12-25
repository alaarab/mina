import XCTest
@testable import Mina

/// Mina keeps its place in the store's list of changes, to find what the other
/// phone has logged. iOS can throw the part away that the place is in.
final class LostPlaceInHistoryTests: XCTestCase {
    private struct Expired: Error {}

    func testAFeedStillCountsWhenThePlaceIsLost() {
        let read = PartnerAlerts.read(after: 3, newest: { 9 }, place: { $0 }) { (_: Int?) -> [Int] in throw Expired() }
        XCTAssertTrue(read.isLost, "or the alarm stays where it was, for a feed she has had")
        XCTAssertEqual(read.changes, [], "nothing old is told")
        XCTAssertEqual(read.place, 9, "from here on it is known again")
    }

    func testAnOrdinaryChange() {
        var asked: Int?
        let read = PartnerAlerts.read(after: 3, newest: { 9 }, place: { $0 }) { (place: Int?) -> [Int] in
            asked = place
            return [4, 5]
        }
        XCTAssertEqual(asked, 3)
        XCTAssertFalse(read.isLost)
        XCTAssertEqual(read.changes, [4, 5])
        XCTAssertEqual(read.place, 5)
        XCTAssertEqual(PartnerAlerts.read(after: 3, newest: { 9 }, place: { $0 }) { (_: Int?) -> [Int] in [] }.place, 3, "nothing new")
    }
}
