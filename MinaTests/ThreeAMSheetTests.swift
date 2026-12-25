import CoreData
import XCTest
@testable import Mina

/// The sheets for somebody who sees them for the first time, half asleep.
final class ThreeAMSheetTests: XCTestCase {
    // MARK: "Did she eat?"

    /// "Log it" had only the bottle behind it.
    func testTheQuestionAfterTheAlarmHasBothAnswers() {
        XCTAssertEqual(TodayLog.answers(lastFeed: .nursing), [.nursing, .bottle])
        XCTAssertEqual(TodayLog.answers(lastFeed: .bottle), [.bottle, .nursing])
        XCTAssertEqual(TodayLog.answers(lastFeed: nil), [.bottle, .nursing], "as it was, without a feed in two days")
    }
}
