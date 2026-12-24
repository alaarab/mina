import XCTest
@testable import Mina

/// The line that puts a number in both units, "48 in is 122 cm.", where it may
/// have been read off in the other one. Nobody should see it on a usual number.
final class OtherUnitTests: XCTestCase {
    private let calendar: Calendar = {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return result
    }()
    private var birth: Date { calendar.date(from: DateComponents(year: 2026, month: 1, day: 31))! }

    private func day(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: birth)! }
    private func months(_ months: Int) -> Date { calendar.date(byAdding: .month, value: months, to: birth)! }

    private func line(_ value: Double, _ quantity: Quantity, on date: Date, opened: Double? = nil) -> String? {
        quantity.inOtherUnit(value, opened: opened, birthDate: birth, on: date, calendar: calendar)
    }

    private func pounds(_ pounds: Double, _ ounces: Double = 0, from growth: GrowthInput = GrowthInput(unit: .imperial), on date: Date) -> String? {
        var growth = growth
        growth.fields.pounds = pounds
        growth.fields.ounces = ounces
        return growth.poundsInKilograms(birthDate: birth, on: date, calendar: calendar)
    }

    /// The value at a percentile, found with the function the app shows percentiles with.
    private func value(at percentile: Double, day: Int, months: Double, _ kind: GrowthStandards.MeasureKind) throws -> Double {
        var (low, high) = (0.5, 150.0)
        for _ in 0..<40 {
            let middle = (low + high) / 2
            let found = try XCTUnwrap(GrowthStandards.percentile(value: middle, ageDays: day, ageMonths: months, kind: kind))
            if found < percentile { low = middle } else { high = middle }
        }
        return low
    }

    /// Calls `body` for every day to 24 months, along the curves WHO prints.
    private func alongEveryCurve(_ body: (_ date: Date, _ kilograms: Double, _ length: Double, _ head: Double, _ place: String) throws -> Void) throws {
        let last = ChildAge.days(birthDate: birth, on: months(24), calendar: calendar)
        XCTAssertEqual(last, 730)
        for day in 0...last {
            let date = self.day(day)
            let months = try XCTUnwrap(ChildAge.months(birthDate: birth, on: date, calendar: calendar))
            for percentile in [3.0, 15, 50, 85, 97] {
                try body(date, value(at: percentile, day: day, months: months, .weight), value(at: percentile, day: day, months: months, .length),
                         value(at: percentile, day: day, months: months, .head), "day \(day), percentile \(percentile)")
            }
        }
    }

    private func hundredths(_ value: Double) -> Double { (value * 100).rounded() / 100 }

    // MARK: Growth

    func testNeverOnAWHOCurve() throws {
        try alongEveryCurve { date, kilograms, length, head, place in
            let metric = GrowthInput(grams: kilograms * 1000, lengthCM: length, headCM: head, unit: .metric).fields
            XCTAssertNil(line(metric.kilograms, .kilograms, on: date), "\(metric.kilograms) kg, \(place)")
            XCTAssertNil(line(metric.length, .length(.metric), on: date), "\(metric.length) cm, \(place)")
            XCTAssertNil(line(metric.head, .head(.metric), on: date), "head \(metric.head) cm, \(place)")

            let imperial = GrowthInput(grams: kilograms * 1000, lengthCM: length, headCM: head, unit: .imperial).fields
            XCTAssertNil(pounds(imperial.pounds, imperial.ounces, on: date), "\(imperial.pounds) lb \(imperial.ounces) oz, \(place)")
            // Before the ounces are typed, and on a scale that shows 7.25.
            XCTAssertNil(pounds(imperial.pounds, on: date), "\(imperial.pounds) lb, \(place)")
            XCTAssertNil(pounds(hundredths(kilograms / 0.45359237), on: date), "\(kilograms) kg in decimal pounds, \(place)")
            XCTAssertNil(line(imperial.length, .length(.imperial), on: date), "\(imperial.length) in, \(place)")
            XCTAssertNil(line(imperial.head, .head(.imperial), on: date), "head \(imperial.head) in, \(place)")
        }
    }

    /// Read off in the other unit, the same numbers all have a line: this one,
    /// or past the limit the one that says why Save is off.
    func testAlwaysOnAWHOCurveInTheOtherUnit() throws {
        try alongEveryCurve { date, kilograms, length, head, place in
            XCTAssertNotNil(pounds(hundredths(kilograms), on: date), "\(kilograms) kg as lb, \(place)")
            XCTAssertNotNil(line(hundredths(kilograms / 0.45359237), .kilograms, on: date) ?? Quantity.kilograms.problem(hundredths(kilograms / 0.45359237)),
                            "\(kilograms) kg in lb as kg, \(place)")
            for (value, metric, imperial) in [(length, Quantity.length(.metric), Quantity.length(.imperial)), (head, .head(.metric), .head(.imperial))] {
                let (cm, inches) = (hundredths(value), hundredths(value / 2.54))
                XCTAssertNotNil(line(inches, metric, on: date), "\(inches) in as cm, \(place)")
                // One or the other, never both.
                XCTAssertNotEqual(line(cm, imperial, on: date) == nil, imperial.problem(cm) == nil, "\(cm) cm as in, \(place)")
            }
        }
    }

    func testOnlyConverts() {
        XCTAssertEqual(line(48, .length(.imperial), on: birth), "48 in is 122 cm.")
        XCTAssertEqual(line(20, .length(.metric), on: birth), "20 cm is 7.75 in.")
        XCTAssertEqual(line(13.5, .head(.metric), on: birth), "13.5 cm is 5.25 in.")
        XCTAssertEqual(line(7.25, .kilograms, on: birth), "7.25 kg is 15 lb 15.7 oz.")
        XCTAssertEqual(pounds(3.25, on: birth), "3.25 lb is 1.47 kg.")
        // Born early and right as typed, she gets the same few words.
        XCTAssertEqual(pounds(3, on: birth), "3 lb is 1.36 kg.")
        XCTAssertNil(pounds(3, 4, on: birth), "nobody types kilograms into both fields")
    }

    /// The same number is usual at one age and not at another.
    func testGoesByHerAgeThatDay() {
        XCTAssertNotNil(line(8, .kilograms, on: day(7)))
        XCTAssertNil(line(8, .kilograms, on: months(8)))
        XCTAssertNil(pounds(8, on: day(7)))
        XCTAssertNotNil(pounds(8, on: months(8)))
    }

    /// Far off both ways, it was not the unit.
    func testNothingWhereTheOtherUnitIsNoBetter() {
        XCTAssertNil(line(4.8, .length(.imperial), on: birth))
        XCTAssertNil(line(5, .length(.metric), on: birth))
        XCTAssertNil(line(30, .kilograms, on: birth))
        XCTAssertNil(pounds(1, on: birth))
        XCTAssertNil(line(0, .length(.imperial), on: birth))
    }

    func testNothingWithoutAChart() {
        let length = Quantity.length(.imperial)
        XCTAssertNil(length.inOtherUnit(48, birthDate: nil, on: birth, calendar: calendar))
        XCTAssertNil(line(48, length, on: day(-1)))
        XCTAssertNotNil(line(35, .length(.metric), on: months(24)))
        XCTAssertNil(line(35, .length(.metric), on: calendar.date(byAdding: .day, value: 1, to: months(24))!))
        XCTAssertNil(line(35, .length(.metric), on: months(30)))
        XCTAssertNil(line(12, .pounds, on: months(30)))
    }

    func testNothingOnWhatTheEntryOpenedWith() {
        XCTAssertNil(line(48, .length(.imperial), on: birth, opened: 48))
        XCTAssertNotNil(line(47, .length(.imperial), on: birth, opened: 48))
        let opened = GrowthInput(grams: 3 * 16 * Measure.gramsPerOunce, unit: .imperial)
        XCTAssertNil(pounds(3, from: opened, on: birth))
        XCTAssertNotNil(pounds(3.25, from: opened, on: birth))
    }

    func testSaveStaysOn() {
        var growth = GrowthInput(unit: .imperial)
        growth.fields.pounds = 3
        growth.fields.length = 48
        XCTAssertNotNil(growth.poundsInKilograms(birthDate: birth, on: birth, calendar: calendar))
        XCTAssertTrue(growth.isWithinLimits)
        XCTAssertTrue(Quantity.milk(.ounces).takes(15))
    }

    // MARK: Bottles

    func testBottlesFromTheLargestQuickPick() {
        let later = months(3)
        XCTAssertEqual(line(15, .milk(.ounces), on: later), "15 oz is 444 ml.")
        XCTAssertEqual(line(6, .milk(.ounces), on: later), "6 oz is 177 ml.")
        XCTAssertNil(line(5.75, .milk(.ounces), on: later))
        XCTAssertEqual(line(450, .milk(.milliliters), on: later), "450 ml is 15.25 oz.")
        XCTAssertEqual(line(180, .milk(.milliliters), on: later), "180 ml is 6 oz.")
        XCTAssertNil(line(175, .milk(.milliliters), on: later))
        for usual in [2, 3, 4, 5] as [Double] { XCTAssertNil(line(usual, .milk(.ounces), on: later)) }
        for usual in [60, 90, 120, 150] as [Double] { XCTAssertNil(line(usual, .milk(.milliliters), on: later)) }
    }

    func testBottlesInHerFirstMonthFromHalfOfThat() {
        for date in [birth, day(27)] {
            XCTAssertEqual(line(10, .milk(.ounces), on: date), "10 oz is 296 ml.")
            XCTAssertEqual(line(3, .milk(.ounces), on: date), "3 oz is 89 ml.")
            XCTAssertNil(line(2.75, .milk(.ounces), on: date))
            XCTAssertEqual(line(90, .milk(.milliliters), on: date), "90 ml is 3 oz.")
            for usual in [10, 15, 30, 60, 85] as [Double] { XCTAssertNil(line(usual, .milk(.milliliters), on: date)) }
        }
        XCTAssertNil(line(3, .milk(.ounces), on: months(1)))
    }

    func testBottlesWithoutABirthday() {
        let milk = Quantity.milk(.ounces)
        XCTAssertNil(milk.inOtherUnit(3, birthDate: nil, on: birth, calendar: calendar))
        XCTAssertNotNil(milk.inOtherUnit(15, birthDate: nil, on: birth, calendar: calendar))
    }

    func testNothingOnTheBottleItOpenedWith() {
        XCTAssertNil(line(7, .milk(.ounces), on: months(6), opened: 7))
        XCTAssertNotNil(line(8, .milk(.ounces), on: months(6), opened: 7))
        // 200 ml, as an editor set to ounces shows it.
        let opened = VolumeUnit.ounces.display(ml: 200)
        XCTAssertNil(line(EntryInput.typed(EntryInput.text(opened), replacing: "").value, .milk(.ounces), on: months(6), opened: opened))
    }

    /// Past the limit there is a line already.
    func testNeverBesideTheReasonSaveIsOff() {
        XCTAssertNil(line(90, .milk(.ounces), on: birth))
        XCTAssertNil(line(52, .length(.imperial), on: birth))
        XCTAssertNil(line(3250, .kilograms, on: birth))
    }
}
