import XCTest
@testable import Mina

/// Control Center gives a control one line beside its symbol, and cuts off the end of it.
/// "Asleep since 12:…" and "Alexandra-… · L…" were what was left there.
final class ControlWordsTests: XCTestCase {
    private let at = Calendar.current.date(bySettingHour: 12, minute: 57, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!

    private func words(name: String?, nursing: Bool, side: NursingSide? = .left) -> [String] {
        var state = ControlState()
        state.hasBaby = true
        state.name = name
        (state.unit, state.lastBottleML) = (.milliliters, 180)
        (state.suggestedSide, state.lastWetAt) = (side, at)
        if nursing { (state.nursingSince, state.nursingSide, state.sleepingSince) = (at, side, at) }
        return [state.bottleValue, state.wetValue, state.nursingValue, state.sleepValue]
    }

    func testWithOneChildEachSaysWhatItIsAbout() {
        let time = Format.time(at)
        XCTAssertEqual(words(name: nil, nursing: true), ["180 ml", "Last \(time)", "Left · \(time)", "Since \(time)"])
        XCTAssertEqual(words(name: nil, nursing: false), ["180 ml", "Last \(time)", "Left next", "Awake"])
        XCTAssertEqual(words(name: nil, nursing: true, side: nil)[2], "Since \(time)")
        XCTAssertEqual(words(name: nil, nursing: false, side: nil)[2], "Start nursing")
    }

    func testWithTwoTheNameTakesThePlaceOfAWord() {
        let time = Format.time(at)
        XCTAssertEqual(words(name: "Alexa", nursing: true), ["Alexa · 180 ml", "Alexa · \(time)", "Alexa · Left", "Alexa · \(time)"])
        XCTAssertEqual(words(name: "Alexa", nursing: false), ["Alexa · 180 ml", "Alexa · \(time)", "Alexa · Left next", "Alexa · Awake"])
        XCTAssertEqual(words(name: "Alexa", nursing: true, side: nil)[2], "Alexa · \(time)")
        XCTAssertEqual(words(name: "Alexa", nursing: false, side: nil)[2], "Alexa · Start")
    }
}
