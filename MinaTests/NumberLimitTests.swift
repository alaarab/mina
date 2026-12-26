import XCTest
@testable import Mina

/// Every number field on the sheets: what is typed stays, and past the limit
/// Save is off with a reason. It used to be cut off at the limit and saved.
final class NumberLimitTests: XCTestCase {
    func testAnUntouchedBottleKeepsTheLastAmount() {
        let ounce = VolumeUnit.millilitersPerOunce
        for ml in [0.25 * ounce, 4.25 * ounce, 120] {
            let start = BottleStart(unit: .ounces, lastML: ml)
            XCTAssertEqual(start.amount, ml / ounce)
            XCTAssertEqual(start.milliliters(for: start.amount), ml)
            let more = Quantity.milk(.ounces).stepped(start.amount, by: 1)
            XCTAssertEqual(start.milliliters(for: more), ml + 0.5 * ounce, accuracy: 0.001)
        }
        let large = BottleStart(unit: .ounces, lastML: 600)
        XCTAssertEqual(large.amount, 20)
        XCTAssertEqual(large.milliliters(for: large.amount), 20 * ounce)
    }

    /// Key by key, as the number pad sends it.
    private func typed(_ keys: String) -> (text: String, value: Double) {
        var shown = (text: "", value: 0.0)
        for key in keys { shown = EntryInput.typed(shown.text + String(key), replacing: shown.text) }
        return shown
    }

    private func check(_ keys: String, in quantity: Quantity, _ words: String?, line: UInt = #line) {
        let (text, value) = typed(keys)
        XCTAssertEqual(text, keys, "stays as typed", line: line)
        XCTAssertEqual(quantity.problem(value), words, line: line)
        XCTAssertEqual(quantity.takes(value), words == nil, "Save", line: line)
    }

    // MARK: Past the limit

    func testSaysWhichUnitItProbablyWas() {
        check("90", in: .milk(.ounces), "That looks like milliliters, and Mina is set to ounces: 90 ml is 3 oz.")
        check("120", in: .milk(.ounces), "That looks like milliliters, and Mina is set to ounces: 120 ml is 4 oz.")
        check("52", in: .length(.imperial), "That looks like centimeters, and Mina is set to inches: 52 cm is 20.5 in.")
        check("34.5", in: .head(.imperial), "That looks like centimeters, and Mina is set to inches: 34.5 cm is 13.5 in.")
        check("3250", in: .kilograms, "That looks like grams: 3250 g is 3.25 kg.")
        check("3250", in: .pounds, "That looks like grams: 3250 g is 7 lb 2.6 oz.")
        check("3250", in: .ounces(alone: true), "That looks like grams: 3250 g is 7 lb 2.6 oz.")
        check("38.5", in: .temperature(.imperial), "That looks like °C, and Mina is set to °F: 38.5 °C is 101.3 °F.")
        check("98.6", in: .temperature(.metric), "That looks like °F, and Mina is set to °C: 98.6 °F is 37 °C.")
    }

    /// 45 can be 45 ml, or 4.5 oz without its point. 325 is no weight in grams.
    func testSaysOnlyTooHighWhereItCouldBeEither() {
        check("45", in: .milk(.ounces), "That is too high. The most is 20 oz.")
        check("610", in: .milk(.ounces), "That is too high. The most is 20 oz.")
        check("1200", in: .milk(.milliliters), "That is too high. The most is 600 ml.")
        // A freezer full can be 250 oz.
        check("250", in: .stash(.ounces), "That is too high. The most is 100 oz.")
        check("3500", in: .stash(.milliliters), "That is too high. The most is 3000 ml.")
        check("325", in: .kilograms, "That is too high. The most is 30 kg.")
        check("725", in: .pounds, "That is too high. The most is 60 lb.")
        check("205", in: .length(.imperial), "That is too high. The most is 50 in.")
        check("502", in: .length(.metric), "That is too high. The most is 127 cm.")
        check("345", in: .head(.metric), "That is too high. The most is 60 cm.")
        check("986", in: .temperature(.imperial), "That is too high. The most is 110 °F.")
        check("385", in: .temperature(.metric), "That is too high. The most is 43 °C.")
    }

    func testTheLimitsThemselves() {
        let limits: [(Quantity, Double)] = [
            (.milk(.ounces), 20), (.milk(.milliliters), 600), (.stash(.ounces), 100), (.stash(.milliliters), 3000),
            (.pounds, 60), (.ounces(alone: false), 15.9), (.kilograms, 30), (.length(.imperial), 50), (.length(.metric), 127),
            (.head(.imperial), 25), (.head(.metric), 60), (.temperature(.imperial), 110), (.temperature(.metric), 43),
        ]
        for (quantity, most) in limits {
            XCTAssertTrue(quantity.takes(most), "\(quantity)")
            XCTAssertFalse(quantity.takes(most + 0.1), "\(quantity)")
            XCTAssertNotNil(quantity.problem(most + 0.1), "\(quantity)")
        }
        XCTAssertFalse(Quantity.temperature(.imperial).takes(89.9))
        XCTAssertFalse(Quantity.temperature(.metric).takes(31.9))
    }

    func testNothingIsSaidWhileARightOneIsBeingTyped() {
        let right: [(String, Quantity)] = [
            ("4.25", .milk(.ounces)), ("120", .milk(.milliliters)), ("40", .stash(.ounces)), ("7", .pounds), ("12.5", .ounces(alone: false)),
            ("3.25", .kilograms), ("20.25", .length(.imperial)), ("52.5", .length(.metric)), ("13.75", .head(.imperial)), ("34,5", .head(.metric)),
            ("98.6", .temperature(.imperial)), ("100.4", .temperature(.imperial)), ("36.9", .temperature(.metric)), ("38.5", .temperature(.metric)),
        ]
        for (keys, quantity) in right {
            for length in 1...keys.count { XCTAssertNil(quantity.problem(typed(String(keys.prefix(length))).value), "\(keys.prefix(length)) of \(keys)") }
            XCTAssertTrue(quantity.takes(typed(keys).value), keys)
        }
    }

    /// Showing a number this long would crash, so the key that makes it is taken back.
    func testAKeyHeldDown() {
        XCTAssertEqual(typed(String(repeating: "9", count: 30)).text, "99999")
        XCTAssertEqual(EntryInput.typed("123456789012345678901234567890", replacing: "4").text, "4", "pasted")
    }

    /// Plus went to the limit from any number above it: 90, one tap, and a 20 oz
    /// bottle could be saved after all.
    func testPlusAndMinusStartFromWhatWasTyped() {
        let milk = Quantity.milk(.ounces)
        XCTAssertEqual(milk.stepped(4, by: 1), 4.5)
        XCTAssertEqual(milk.stepped(19.75, by: 1), 20)
        XCTAssertEqual(milk.stepped(0.25, by: -1), 0)
        XCTAssertEqual(milk.stepped(90, by: 1), 90)
        XCTAssertEqual(milk.stepped(90, by: -1), 89.5)
        XCTAssertEqual(milk.steps(from: 4), 0...20)
        XCTAssertEqual(milk.steps(from: 90), 0...90)
        XCTAssertEqual(Quantity.temperature(.imperial).steps(from: 38.5), 38.5...110)
    }

    // MARK: Already in the log

    /// 600 ml, opened on a phone set to ounces. Correcting the time has to work.
    func testAnAmountPastTheLimitCanStay() {
        let opened = VolumeUnit.ounces.display(ml: 600)
        let milk = Quantity.milk(.ounces)
        XCTAssertGreaterThan(opened, 20)
        XCTAssertTrue(milk.takes(opened, opened: opened))
        XCTAssertNil(milk.problem(opened, opened: opened))
        XCTAssertTrue(milk.takes(typed(EntryInput.text(opened)).value, opened: opened), "the same number typed again")
        XCTAssertTrue(milk.takes(4, opened: opened))
        XCTAssertFalse(milk.takes(21, opened: opened))
        XCTAssertNotNil(milk.problem(21, opened: opened))
    }

    func testAWeightPastTheLimitCanStay() {
        for unit in BodyUnit.allCases {
            var growth = GrowthInput(grams: 32_500, lengthCM: 140, headCM: 65, unit: unit)
            XCTAssertTrue(growth.isWithinLimits, "\(unit)")
            growth.fields.length = 20
            XCTAssertTrue(growth.isWithinLimits, "\(unit), another field corrected")
            XCTAssertEqual(growth.grams, 32_500)
            growth.fields.head = 99
            XCTAssertFalse(growth.isWithinLimits, "\(unit)")
        }
    }

    // MARK: A weight in two fields

    func testEveryFieldOfAMeasurementCounts() {
        func growth(_ unit: BodyUnit, _ change: (inout GrowthInput.Fields) -> Void) -> Bool {
            var growth = GrowthInput(unit: unit)
            change(&growth.fields)
            return growth.isWithinLimits
        }
        XCTAssertTrue(growth(.imperial) { $0.pounds = 7; $0.ounces = 4; $0.length = 20; $0.head = 13.5 })
        XCTAssertFalse(growth(.imperial) { $0.pounds = 3250 })
        XCTAssertFalse(growth(.imperial) { $0.length = 52 })
        XCTAssertFalse(growth(.imperial) { $0.head = 34 })
        XCTAssertTrue(growth(.metric) { $0.kilograms = 3.25; $0.length = 52; $0.head = 34 })
        XCTAssertFalse(growth(.metric) { $0.kilograms = 3250 })
    }

    /// A scale that shows only ounces says 118. Beside pounds, 16 and more is a
    /// slip: 7 lb 75 oz is 7.5 without its point.
    func testOuncesAloneAreTheWholeWeight() {
        var growth = GrowthInput(unit: .imperial)
        growth.fields.ounces = typed("118").value
        XCTAssertTrue(growth.isWithinLimits)
        XCTAssertEqual(growth.grams, 118 * Measure.gramsPerOunce, accuracy: 0.001)
        XCTAssertEqual(growth.ouncesInPounds, "118 oz is 7 lb 6 oz.")

        growth.fields.pounds = 7
        XCTAssertFalse(growth.isWithinLimits)
        XCTAssertNil(growth.ouncesInPounds)
        XCTAssertEqual(growth.ounces.problem(118), "That is too high. Beside pounds, the most is 15.9 oz.")

        growth.fields.ounces = 6
        XCTAssertTrue(growth.isWithinLimits)
        growth.fields.pounds = 0
        XCTAssertNil(growth.ouncesInPounds, "6 oz needs no explaining")

        growth.fields.ounces = 961   // 60 lb and an ounce
        XCTAssertFalse(growth.isWithinLimits)
    }
}
