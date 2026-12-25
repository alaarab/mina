import CoreData
import XCTest
@testable import Mina

/// A shortcut made while a parent had her in a log of their own. After joining the
/// partner's they tapped "Keep both", and Mina counts her once, by the log it shows.
final class SiriOneLogTests: XCTestCase {
    private let own = UUID(), shared = UUID(), ben = UUID()

    func testAShortcutForHerGoesIntoTheLogMinaShows() {
        let offered = [BabyEntity(id: shared, name: "Ada"), BabyEntity(id: ben, name: "Ben")]
        XCTAssertEqual(BabyChoice.log(of: BabyEntity(id: own, name: "ada"), among: offered), shared, "Siri said it was logged, and Today didn't have it")
        for one in offered { XCTAssertEqual(BabyChoice.log(of: one, among: offered), one.id) }
    }

    /// `LogbookError.logGone` is said for her, and nobody else gets the bottle.
    func testALogThatIsGoneStaysGone() {
        let gone = BabyEntity(id: own, name: "A baby no longer in Mina")
        XCTAssertEqual(BabyChoice.log(of: gone, among: [BabyEntity(id: ben, name: "Ben")]), own)
        XCTAssertEqual(BabyChoice.log(of: gone, among: []), own)
        XCTAssertNil(BabyChoice.log(of: nil, among: [BabyEntity(id: ben, name: "Ben")]))
    }
}
