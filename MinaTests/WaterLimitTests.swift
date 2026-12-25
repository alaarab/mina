import XCTest
@testable import Mina

/// Two of the AAP's pages differ: "limit water to no more than 1 cup (8 ounces) each day" and "don't give more than
/// 4 ounces (120 mL) of extra water per day. On hot days, can give up to 8 ounces". Mina had only the first.
final class WaterLimitTests: XCTestCase {
    func testTheStricterPageCounts() throws {
        let line = Guidance.water
        let usual = try XCTUnwrap(line.range(of: "4 oz (120 ml) a day")), hot = try XCTUnwrap(line.range(of: "8 oz (240 ml) on a hot day"))
        XCTAssertLessThan(usual.lowerBound, hot.lowerBound)
        XCTAssertTrue(line.hasPrefix("No water before about 6 months"))
    }

    func testAskHasTheSameLine() {
        let now = Date.now, birth = Calendar.current.date(byAdding: .month, value: -8, to: now)
        XCTAssertEqual(FoodAdvice.lines(for: "How much water can she have?", birthDate: birth, on: now), [Guidance.water])
    }
}
