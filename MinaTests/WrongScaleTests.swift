import XCTest
@testable import Mina

/// A thermometer in °C and a Mina set to °F, or the other way round, a weight
/// in grams, and a decimal point that didn't get typed.
final class WrongScaleTests: XCTestCase {
    /// Key by key, as the number pad sends it.
    private func typed(_ keys: String) -> Double {
        var shown = "", value = 0.0
        for key in keys {
            let step = EntryInput.typed(shown + String(key), replacing: shown, maximum: EntryInput.anyMeasurement)
            (shown, value) = (step.text, step.value)
        }
        return value
    }

    private func canBeSaved(_ value: Double, imperial: Bool) -> Bool {
        EntryInput.temperatures(imperial: imperial).contains(EntryInput.tenths(value))
    }

    func testAReadingInCelsiusIsNotSavedAsFahrenheitAndStillWarns() throws {
        let value = typed("38.5")
        XCTAssertFalse(canBeSaved(value, imperial: true))
        XCTAssertTrue(EntryInput.isFever(typed: value), "38.5 °C is a call to the doctor, whatever Mina is set to")
        XCTAssertTrue(try XCTUnwrap(EntryInput.temperatureProblem(value, imperial: true)).hasPrefix("That looks like °C"))
        XCTAssertFalse(EntryInput.isFever(typed: typed("37.2")))
    }

    func testAReadingInFahrenheitIsNotCutOffAt43Degrees() throws {
        let value = typed("98.6")
        XCTAssertEqual(value, 98.6)
        XCTAssertFalse(canBeSaved(value, imperial: false))
        XCTAssertFalse(EntryInput.isFever(typed: value), "98.6 °F is no fever")
        XCTAssertTrue(try XCTUnwrap(EntryInput.temperatureProblem(value, imperial: false)).hasPrefix("That looks like °F"))
        XCTAssertTrue(EntryInput.isFever(typed: typed("100.4")))
    }

    func testAMissingDecimalPointIsNotSaved() {
        for (keys, imperial) in [("986", true), ("1004", true), ("385", false)] {
            let value = typed(keys)
            XCTAssertFalse(canBeSaved(value, imperial: imperial), keys)
            XCTAssertNotNil(EntryInput.temperatureProblem(value, imperial: imperial), keys)
            XCTAssertFalse(EntryInput.isFever(typed: value), keys)
        }
    }

    func testAWeightInGramsIsNotSavedAsThirtyKilograms() throws {
        var growth = GrowthInput(unit: .metric)
        growth.fields.kilograms = typed("3250")
        XCTAssertEqual(try XCTUnwrap(growth.problem), "That looks like grams. In kilograms it is 3.25.")
        growth.fields.kilograms = typed("325")
        XCTAssertNotNil(growth.problem)
        growth.fields.kilograms = typed("3.25")
        XCTAssertNil(growth.problem)
        XCTAssertEqual(growth.grams, 3250, accuracy: 0.001)
        // Already in the log, or typed in pounds: nothing to say.
        XCTAssertNil(GrowthInput(grams: 30_000, unit: .metric).problem)
        XCTAssertNil(GrowthInput(grams: 40_000, unit: .imperial).problem)
    }

    func testNothingIsSaidWhileARightOneIsBeingTyped() {
        for (keys, imperial) in [("98.6", true), ("100.4", true), ("36.9", false), ("38.5", false)] {
            for length in 1...keys.count {
                XCTAssertNil(EntryInput.temperatureProblem(typed(String(keys.prefix(length))), imperial: imperial), String(keys.prefix(length)))
            }
            XCTAssertTrue(canBeSaved(typed(keys), imperial: imperial), keys)
        }
    }
}
