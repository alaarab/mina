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

    // MARK: A number nobody measured

    /// The sheet opened with 98.6, so Save alone wrote down that she had no fever.
    func testATemperatureStartsEmpty() {
        for unit in BodyUnit.allCases {
            let reading = Quantity.temperature(unit), usual = unit.isImperial ? 98.6 : 37
            XCTAssertFalse(reading.takes(0), "nothing to save")
            XCTAssertNil(reading.problem(0), "and nothing wrong yet")
            XCTAssertEqual(reading.nudged(from: 0, to: 0.1), usual, "nobody steps up from 0")
            XCTAssertEqual(reading.nudged(from: usual, to: usual + 0.1), usual + 0.1)
        }
        XCTAssertEqual(Quantity.milk(.ounces).nudged(from: 0, to: 0.5), 0.5)
    }
}
