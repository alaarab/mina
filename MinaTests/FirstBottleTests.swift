import XCTest
@testable import Mina

final class FirstBottleTests: XCTestCase {
    private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!; return c }()
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 9, day: 24, hour: 3))! }
    private func born(_ daysAgo: Int) -> Date { calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now))! }
    private func first(_ days: Int, _ unit: VolumeUnit) -> String? {
        FirstBottle.milliliters(birthDate: born(days), unit: unit, now: now, calendar: calendar).map(unit.format(ml:))
    }

    func testATwoDayOldStartsSmall() {
        XCTAssertEqual(first(2, .ounces), "1.5 oz")
        XCTAssertEqual(first(2, .milliliters), "40 ml")
        XCTAssertEqual(first(0, .ounces), "1.5 oz")
    }

    /// The amount on the sheet is never one the guide on the next tab contradicts.
    func testEveryAgeStartsInsideTheGuidesRange() throws {
        for days in 0..<400 {
            for unit in VolumeUnit.allCases {
                let range = Guidance.stage(birthDate: born(days), on: now, calendar: calendar).expectation.mlPerFeed
                let ml = FirstBottle.milliliters(birthDate: born(days), unit: unit, now: now, calendar: calendar)
                XCTAssertEqual(ml == nil, range == nil, "\(days) days")
                if let ml, let range { XCTAssertTrue(range.contains(ml), "\(days) days: \(unit.format(ml: ml))") }
            }
        }
    }

    func testAnAmountAlreadyThereStays() throws {
        let name = "FirstBottleTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }
        FirstBottle.start(birthDate: born(2), now: now, in: defaults)
        XCTAssertGreaterThan(defaults.double(forKey: Prefs.lastBottleKey), 0)
        defaults.set(120.0, forKey: Prefs.lastBottleKey)
        FirstBottle.start(birthDate: born(2), now: now, in: defaults)
        XCTAssertEqual(defaults.double(forKey: Prefs.lastBottleKey), 120)
    }
}
