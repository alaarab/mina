import XCTest
@testable import Mina

/// What a parent of a one- or two-year-old types at the end of a day. Ask's words were gathered from parents of
/// babies: a toddler's ordinary evening had the signs of illness in it, and her emergencies had words of their own.
final class AskToddlerTests: XCTestCase {
    private struct Shown {
        let cards, help, answers, atHerAge: [String]
        let development: AskDevelopment.Found?
    }

    /// Everything Ask looks up, the way `AskView` does without the model.
    private func ask(_ question: String, _ months: Int) -> Shown {
        let now = Date.now, calendar = Calendar.current, region = HelpRegion.unitedStates
        let birth = calendar.date(byAdding: .day, value: -3, to: calendar.date(byAdding: .month, value: -months, to: now)!)!
        let stage = Guidance.stage(birthDate: birth, on: now)
        let cards = AskEmergencies.topics(for: question, ageDays: ChildAge.days(birthDate: birth, on: now), in: region)
        return Shown(cards: cards.map(\.id), help: AskSafety.help(for: question, stage: stage, in: region),
                     answers: AskQuestions.answers(for: question, birthDate: birth, isEmergency: !cards.isEmpty, in: region).map(\.title),
                     atHerAge: AskAtHerAge.lines(for: question, stage: stage, isEmergency: !cards.isEmpty, in: region),
                     development: AskDevelopment.find(for: question, birthDate: birth, in: region))
    }

    private let tantrums = ParentQuestions.tantrums.title, picky = ParentQuestions.picky.title, sun = ParentQuestions.outside.title

    // MARK: Emergencies

    /// "She ate a bunch of gummy vitamins" had nothing at all.
    func testALotOfVitaminsOrSomebodysPills() {
        for question in ["she ate a bunch of gummy vitamins", "she ate a handful of vitamins", "he ate all the vitamins", "she ate the whole bottle of gummy vitamins", "she ate like ten gummy vitamins",
                         "she got the vitamin bottle open and ate a lot of them", "she opened the vitamins and ate some", "i think she took one of grandpa's heart pills", "she swallowed two of my pills", "she chewed some of my iron tablets", "found an empty melatonin gummy bottle next to her", "the tylenol bottle was open and empty", "she ate dishwasher powder"] {
            for months in [14, 26] { XCTAssertTrue(ask(question, months).cards.contains("poison"), question) }
        }
    }

    func testHerDailyVitaminIsNoPoison() {
        for question in ["she had her vitamin", "did she have her vitamin today", "does she still need vitamin d", "she took all her medicine", "she loves her gummy vitamins", "i gave her a vitamin with breakfast",
                         "she ate a lot and had her vitamin d", "she ate all her dinner and took her vitamin", "which gummy vitamins should she take", "she took two of my socks", "can she take gummy vitamins"] {
            XCTAssertEqual(ask(question, 26).cards, [], question)
        }
    }

    func testHerFaceWasUnder() {
        for question in ["i pulled her out of the bathtub, her face was under", "her head went under for a second", "she slipped in the bath and her face was under"] { XCTAssertTrue(ask(question, 24).cards.contains("other"), question) }
        for question in ["her head is under the 5th percentile", "her face was under the blanket"] { XCTAssertFalse(ask(question, 24).cards.contains("other"), question) }
    }

    func testItGoesToTheGuide() {
        for question in ["she's having trouble swallowing and drooling a lot", "she can't swallow"] { XCTAssertTrue(ask(question, 29).cards.contains("swallowed"), question) }
        XCTAssertTrue(ask("bug spray in her face", 19).cards.contains("contact"))
        for question in ["she won't swallow her peas", "is it ok to use bug spray on her arms", "how do i empty the diaper pail", "she drank a whole bottle", "she emptied her bottle"] { XCTAssertEqual(ask(question, 19).cards, [], question) }
    }

    /// Had how often to put sunscreen on.
    func testSunscreenInHerEyes() {
        for question in ["she got sunscreen spray in her eyes", "spray sunscreen went in her eye"] { XCTAssertEqual(ask(question, 28).cards, ["contact"], "\(question): as with hair spray and bug spray") }
        for question in ["she got sunscreen spray in her eyes", "sunscreen got in her eyes", "she rubbed sunscreen into her eyes"] { XCTAssertFalse(ask(question, 28).answers.contains(sun), question) }
        XCTAssertTrue(ask("what sunscreen should i use", 28).answers.contains(sun))
    }
}
