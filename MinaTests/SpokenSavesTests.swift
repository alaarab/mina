import XCTest
@testable import Mina

/// What VoiceOver says where the screen only shows it: a sheet that saved and closed,
/// a stepper's number, a line under what is being typed.
final class SpokenSavesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    private func logged(_ kind: EntryKind, unit: VolumeUnit = .ounces, until end: Date? = nil, _ configure: (LogEntry) -> Void = { _ in }) -> String {
        Spoken.logged(looseEntry(kind, at: now.addingTimeInterval(-600), until: end, configure), unit: unit, now: now)
    }

    func testWhatASheetSavedIsSaidInWords() {
        XCTAssertEqual(logged(.bottle) { $0.amountML = 4 * VolumeUnit.millilitersPerOunce }, "Bottle, 4 ounces, logged")
        XCTAssertEqual(logged(.bottle, unit: .milliliters) { $0.amountML = 120 }, "Bottle, 120 milliliters, logged")
        XCTAssertEqual(logged(.tummyTime, until: now.addingTimeInterval(-300)), "Tummy time, 5 minutes, logged")
        XCTAssertEqual(logged(.medicine) { $0.label = "Vitamin D · 400 IU" }, "Vitamin D, 400 IU, logged")
        XCTAssertEqual(logged(.bath), "Bath, logged")
        XCTAssertEqual(logged(.note) { $0.note = "Fussy all evening, then slept" }, "Note, logged", "nobody needs their own note read back")
    }

    /// "20 in" was read as the word.
    func testAMeasurementIsSaidWithItsUnits() {
        XCTAssertEqual(Spoken.measures("7 lb 6 oz · 20 in · head 14.5 in"), "7 pounds 6 ounces, 20 inches, head 14.5 inches")
        XCTAssertEqual(Spoken.measures("48 in is 122 cm."), "48 inches is 122 cm.")
        XCTAssertEqual(Spoken.measures("That is too high. The most is 60 lb."), "That is too high. The most is 60 pounds.")
        XCTAssertEqual(Spoken.measures("1 lb 1 oz"), "1 pound 1 ounce")
        XCTAssertEqual(Spoken.text("2 in the morning"), "2 in the morning", "a note is left alone")
    }

    func testAStepperSaysItsNumber() {
        XCTAssertEqual(Spoken.amount(4.5, .milk(.ounces)), "4.5 ounces")
        XCTAssertEqual(Spoken.amount(1, .milk(.ounces)), "1 ounce")
        XCTAssertEqual(Spoken.amount(0, .milk(.milliliters)), "0 milliliters")
        XCTAssertEqual(Spoken.amount(1, .length(.imperial)), "1 inch")
        XCTAssertEqual(Spoken.amount(98.6, .temperature(.imperial)), "98.6 degrees Fahrenheit")
        // Steps of 0.1 drift: 100.39999 is what is behind "100.4".
        XCTAssertEqual(Spoken.amount(100.39999999, .temperature(.imperial)), "100.4 degrees Fahrenheit")
    }

    /// "Pounds in pounds".
    func testAFieldIsNamedOnce() {
        XCTAssertEqual(Spoken.field("Pounds", .pounds), "Pounds")
        XCTAssertEqual(Spoken.field("Ounces", .ounces(alone: false)), "Ounces")
        XCTAssertEqual(Spoken.field("Weight", .kilograms), "Weight in kilograms")
        XCTAssertEqual(Spoken.field("Reading", .temperature(.metric)), "Reading in degrees Celsius")
    }
}
