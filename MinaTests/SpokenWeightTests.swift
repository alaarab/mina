import XCTest
@testable import Mina

/// "Mina weighs 4.25 kilos": what a metric family says, and what gets logged.
final class SpokenWeightTests: XCTestCase {
    private var metric: [BabyWeight] { BabyWeight.allCases.filter { $0.rawValue.hasPrefix("kg") } }

    func testEveryFiftyGramsOverTheRangeOfThePounds() {
        XCTAssertEqual(metric.map(\.grams), Array(stride(from: 2300, through: 7200, by: 50)))
        XCTAssertEqual(BabyWeight.kg4_25.grams, 4250)
        XCTAssertEqual(BabyWeight.kg3.grams, 3000)
        XCTAssertEqual(BabyWeight.kg7_05.grams, 7050)
        let pounds = BabyWeight.allCases.filter { !$0.rawValue.hasPrefix("kg") }.map(\.grams)
        XCTAssertEqual(pounds.min()!, metric.map(\.grams).min()!, accuracy: 50)
        XCTAssertEqual(pounds.max()!, metric.map(\.grams).max()!, accuracy: 50)
    }

    /// A case under the wrong title would log a weight nobody said.
    func testWhatIsHeardIsWhatIsLogged() throws {
        for weight in metric {
            let title = try XCTUnwrap(BabyWeight.caseDisplayRepresentations[weight]).title.key
            XCTAssertEqual(title.replacingOccurrences(of: " kilograms", with: " kg"), Measure.weight(grams: weight.grams, unit: .metric))
        }
    }
}
