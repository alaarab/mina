import XCTest
@testable import Mina

/// "99.5 under her arm" at five weeks showed the rectal limit, 100.4, and sounded like no fever.
final class AskArmpitTests: XCTestCase {
    private let underArm = Guidance.armpitFeverUnderThreeMonths, rectal = Guidance.feverUnderThreeMonths

    private func asked(_ question: String, _ days: Int?) -> (lines: [String], emergencies: [String]) {
        let stage = days.map { Guidance.stage(forAgeDays: $0) }, emergencies = AskEmergencies.topics(for: question, ageDays: days)
        return (AskSafety.aboveTheAnswer(to: question, stage: stage, emergencies: emergencies), emergencies.map(\.id))
    }

    func testAReadingUnderHerArmIsAFeverFrom99() {
        for days in [3, 20, 35, 60, 88, nil] {
            for question in ["Her temperature is 99.5 under her arm", "99.5 under her arm", "armpit temp 99", "underarm it says 37.5", "temp is 37,2 in the armpit",
                             "under his arm his temp is 99.1", "I took it under the arm and got 99.9°F, she's 40 days old", "100.6 under her left arm, is that a fever"] {
                XCTAssertEqual(asked(question, days).lines, [underArm], "\(question), \(days ?? -1) days")
                XCTAssertEqual(AskSafety.guideReply(for: question, stage: days.map { Guidance.stage(forAgeDays: $0) }).help, [underArm], "without the model: \(question)")
            }
            XCTAssertEqual(asked("temp 99.3 under her arm but 99.9 rectal", days).lines, [underArm, rectal], "both were asked about")
        }
    }

    /// In her first month "temperature ... under" was read as a temperature that is too low.
    func testUnderHerArmIsNotALowTemperature() {
        for days in [3, 20] {
            for question in ["Her temperature is 99.5 under her arm", "under her arm her temp is 99.5", "her temp is 98.6 under the arm"] { XCTAssertEqual(asked(question, days).emergencies, [], question) }
            for question in ["her temperature is under 96", "her temp dropped to 95 under her arm"] { XCTAssertEqual(asked(question, days).emergencies, ["newborn"], question) }
        }
    }

    func testALowerReadingAnotherPlaceOrAnOlderBabyIsAsBefore() {
        for question in ["Her temperature is 98.6 under her arm", "her temp is 37.1 in the armpit", "temp under her arm 97.9, she is 40 days old and weighs 9.9 lb", "her temperature is 99.5", "99.5 rectal temp"] {
            XCTAssertEqual(asked(question, 35).lines, [rectal], question)
        }
        for days in [95, 150, 200, 900] { XCTAssertFalse(asked("Her temperature is 99.5 under her arm", days).lines.contains(underArm), "\(days) days") }
    }
}
