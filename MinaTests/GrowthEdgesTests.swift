import CoreData
import XCTest
@testable import Mina

/// What stands next to a weight, at the ends of WHO's charts and of her first two years.
final class GrowthEdgesTests: XCTestCase {
    private var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return result
    }
    private func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))! }
    private var born: Date { at(2026, 3, 10) }

    private func labels(_ date: Date, born: Date? = nil, kg: Double = 0, cm: Double = 0) -> [String] {
        let entry = looseEntry(.growth, at: date) { $0.weightGrams = kg * 1000; $0.lengthCM = cm }
        return GrowthStandards.results(for: entry, birthDate: born ?? self.born, calendar: calendar).map(\.label)
    }

    /// WHO's 1st and 99th percentiles at 12 months, girls: 6.8 and 12 kg.
    func testTheEndsAreNotGivenANumber() {
        XCTAssertEqual(labels(at(2027, 3, 10), kg: 6.7), ["Weight <1st percentile"])
        XCTAssertEqual(labels(at(2027, 3, 10), kg: 12.2), ["Weight >99th percentile"])
        XCTAssertEqual(labels(at(2027, 3, 10), kg: 1), ["Weight <1st percentile"])
        XCTAssertEqual(labels(at(2027, 3, 10), kg: 40), ["Weight >99th percentile"])
    }

    func testFromTheHourSheWasBornToHerSecondBirthday() {
        XCTAssertEqual(labels(at(2026, 3, 10, 1), kg: 3.2322), ["Weight 50th percentile"])
        XCTAssertEqual(labels(at(2026, 3, 9, 23), kg: 3.2322), [])
        // WHO's length table, lying down, has a row for 24 months. Its table for
        // standing begins there too, 0.7 cm lower, and Mina has none of it.
        XCTAssertEqual(labels(at(2028, 3, 10, 23), kg: 11.477, cm: 86.415), ["Weight 50th percentile", "Length 50th percentile"])
        XCTAssertEqual(labels(at(2028, 3, 11), kg: 11.477, cm: 86.415), [])
    }

    func testTwiceInADayAndABirthdayPutRight() {
        XCTAssertEqual(labels(at(2026, 4, 7, 9), kg: 4.0987), ["Weight 50th percentile"])
        XCTAssertEqual(labels(at(2026, 4, 7, 18), kg: 4.0987), ["Weight 50th percentile"], "the same day is the same age")
        XCTAssertEqual(labels(at(2026, 4, 7, 9), born: at(2026, 3, 17), kg: 3.8352), ["Weight 50th percentile"], "three weeks old after all")
    }

    /// The AAP to parents: "It is the rate and trend in your child's growth that
    /// is important, rather than the specific number."
    func testTheWordsUnderThemSayWhatOneNumberIsWorth() throws {
        XCTAssertTrue(GrowthStandards.about.contains("AAP") && GrowthStandards.about.contains("over time"))
        let content = ReportContent(babyName: "Mina", birthDate: born, age: "", stats: [], entries: [], growth: [looseEntry(.growth, at: at(2026, 4, 7)) { $0.weightGrams = 4099 }],
                                    milestones: [], unit: .milliliters, calendar: calendar)
        let footnote = try XCTUnwrap(content.sections.first?.footnote)
        for words in [GrowthStandards.about, footnote] {
            XCTAssertTrue(words.contains("not a diagnosis"), words)
            XCTAssertTrue(words.contains("from her birthday"), "for a baby born early, the doctor may count otherwise: \(words)")
        }
    }
}
