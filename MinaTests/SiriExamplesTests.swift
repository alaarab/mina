import XCTest
@testable import Mina

/// Every phrase Settings, Today and the first screen suggest has to be one Siri takes.
final class SiriExamplesTests: XCTestCase {
    func testAmountsFollowTheUnits() {
        let metric = SiriExamples.phrases(bottles: .milliliters, body: .metric).joined(separator: "\n")
        XCTAssertTrue(metric.contains("My baby just ate 90 milliliters"))
        XCTAssertTrue(metric.contains("My baby weighs 3.3 kilograms"))
        for word in ["ounce", "pound"] { XCTAssertFalse(metric.contains(word), word) }

        let american = SiriExamples.phrases(bottles: .ounces, body: .imperial).joined(separator: "\n")
        XCTAssertTrue(american.contains("My baby just ate 3 ounces"))
        XCTAssertTrue(american.contains("My baby weighs 7 pounds 4 ounces"))
        XCTAssertFalse(american.contains("milliliters"))
    }

    /// The two settings are separate: milliliters in the bottle, pounds on the scale.
    func testMixedUnits() {
        let phrases = SiriExamples.phrases(bottles: .milliliters, body: .imperial)
        XCTAssertTrue(phrases.contains("My baby just ate 90 milliliters"))
        XCTAssertTrue(phrases.contains("My baby weighs 7 pounds 4 ounces"))
    }

    func testSiriKnowsTheAmounts() {
        let amounts = Set(FeedAmount.caseDisplayRepresentations.values.map { $0.title.key })
        for unit in VolumeUnit.allCases { XCTAssertTrue(amounts.contains(SiriExamples.bottle(unit)), SiriExamples.bottle(unit)) }
        let weights = Set(BabyWeight.caseDisplayRepresentations.values.map { $0.title.key })
        for unit in BodyUnit.allCases { XCTAssertTrue(weights.contains(SiriExamples.weight(unit)), SiriExamples.weight(unit)) }
    }

    /// Siri matches a phrase by the app's name or one of its alternates.
    func testEveryPhraseHasTheTrigger() {
        for body in BodyUnit.allCases {
            for phrase in SiriExamples.phrases(bottles: .ounces, body: body) {
                XCTAssertTrue(["mina", "my baby"].contains { phrase.lowercased().contains($0) }, phrase)
            }
        }
    }
}
