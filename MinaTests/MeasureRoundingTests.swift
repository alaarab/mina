import XCTest
@testable import Mina

/// One parent logs in kilograms and Celsius, the other reads pounds and
/// Fahrenheit, so any metric value has to come out as a scale would show it.
final class MeasureRoundingTests: XCTestCase {
    func testOuncesCarryIntoPounds() {
        XCTAssertEqual(Measure.weight(grams: 3175, unit: .imperial), "7 lb 0 oz")
        XCTAssertEqual(Measure.weight(grams: 3170, unit: .imperial), "6 lb 15.8 oz")
        XCTAssertEqual(Measure.weight(grams: 453, unit: .imperial), "1 lb 0 oz")
        for grams in 400...20_000 {
            let text = Measure.weight(grams: Double(grams), unit: .imperial) ?? ""
            XCTAssertFalse(text.contains(" 16 oz"), "\(grams) g: \(text)")
        }
    }

    func testFahrenheitHasOneDecimal() {
        XCTAssertEqual(Measure.temperature(celsius: 37.3, unit: .imperial), "99.1 °F")
        XCTAssertEqual(Measure.temperature(celsius: 38, unit: .imperial), "100.4 °F")
        XCTAssertEqual(Measure.temperature(celsius: 37.8, unit: .imperial), "100 °F")
        XCTAssertEqual(Measure.temperature(celsius: 37.36, unit: .metric), "37.4 °C")
    }
}
