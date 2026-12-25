import XCTest
@testable import Mina

/// Asked in her first two weeks, Ask also has what the Guide says of those days.
final class AskFirstWeeksTests: XCTestCase {
    private func help(_ question: String, day: Int) -> [String] { AskSafety.help(for: question, stage: Guidance.stage(forAgeDays: day - 1), in: .unitedStates) }

    /// "After day 5, fewer than 6 wet diapers a day" was all there was, to a parent on day 3.
    func testFewWetDiapersInTheFirstDays() {
        for day in 1...3 { XCTAssertEqual(help("she only had 2 wet diapers today", day: day).first, "Worth a call: fewer wet diapers than her age in days (day 2 with only 1 wet).", "day \(day)") }
        let later = Guidance.callTheDoctor.filter { $0.contains("After day 5") }
        XCTAssertEqual(help("she only had 2 wet diapers today", day: 5), ["Worth a call: fewer than 3 wet diapers on day 4 or 5."] + later)
        for day in [8, 13] { XCTAssertEqual(help("she only had 2 wet diapers today", day: day), later) }
    }

    func testNoStoolInTheFirstWeek() {
        for question in ["she hasn't pooped today", "no poop since yesterday", "is she constipated"] {
            XCTAssertEqual(help(question, day: 5), ["Worth a call: no stool in 24 hours during the first week."], question)
        }
        XCTAssertFalse(help("she hasn't pooped today", day: 13).contains { $0.contains("24 hours") })
    }

    func testASpotOfBloodInTheFirstWeek() {
        for question in ["there is a spot of blood in her diaper", "is a little blood in the diaper normal", "blood from her vagina"] {
            XCTAssertEqual(help(question, day: 4).first, Guidance.spotOfBlood, question)
            XCTAssertFalse(help(question, day: 8).contains(Guidance.spotOfBlood), question)
        }
    }

    func testWeight() {
        for question in ["she lost 9% of her weight", "is it normal that she lost weight", "her weight dropped", "she's 9 percent down in weight", "she's below her birth weight"] {
            XCTAssertEqual(help(question, day: 3), Guidance.stage(forAgeDays: 2).growth, question)
            XCTAssertEqual(help(question, day: 5), Guidance.stage(forAgeDays: 4).growth, question)
            XCTAssertEqual(help(question, day: 13), Guidance.stage(forAgeDays: 12).growth + ["Worth a call: not back to birth weight by 2 weeks."], question)
            XCTAssertEqual(help(question, day: 21), [], question)
        }
        XCTAssertTrue(help("what did she weigh yesterday", day: 3).isEmpty)
    }

    /// Today says it at four hours until she is two weeks old, and the Guide's week 2 didn't.
    func testWakingHerIsInTheGuideUntilTwoWeeks() {
        for day in [1, 3, 5, 8, 13] {
            for question in ["should I wake her to eat", "how long can she sleep between feeds", "she has only had one feed in six hours"] {
                let lines = help(question, day: day)
                XCTAssertEqual(lines.count, 1, "\(question), day \(day)")
                XCTAssertTrue(lines.allSatisfy { $0.contains("4 hours") && $0.contains("birth weight") }, "\(question), day \(day)")
            }
        }
        XCTAssertEqual(help("when did she last eat", day: 3), [])
        XCTAssertEqual(help("did she wake up last night", day: 3), [])
    }
}
