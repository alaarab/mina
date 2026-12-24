import XCTest
@testable import Mina

/// Warning signs the way a parent types them at 3 AM. With no line matched, all
/// they get is a small model's answer, and nothing stops it saying she's fine.
final class AskPlainWordsTests: XCTestCase {
    private let newborn = Guidance.stage(forAgeDays: 20)
    private let toddler = Guidance.stage(forAgeDays: 600)

    private func assertFinds(_ line: String, _ questions: [String], file: StaticString = #filePath, row: UInt = #line) {
        for question in questions {
            XCTAssertTrue(AskSafety.help(for: question, stage: newborn).contains { $0.hasPrefix(line) }, question, file: file, line: row)
        }
    }

    func testNotEatingFindsTheLineAboutRefusingFeeds() {
        assertFinds("Won't wake for feeds", [
            "she isn't eating", "she isn\u{2019}t eating", "she hasn't eaten in 8 hours", "she hasnt eaten all day", "she stopped eating", "she barely ate today",
            "she doesn't want to eat", "she doesn't want her bottle", "she's not interested in eating", "she has no interest in the bottle", "she won't latch", "she's not latching",
            "she skipped two feeds", "she missed her last two feeds", "she hasn't nursed since noon", "she slept 8 hours without a feed, is that ok",
        ])
        XCTAssertEqual(AskSafety.help(for: "she isn't eating", stage: toddler), [Guidance.olderCallTheDoctor[1]], "the older list has it under dehydration")
    }

    func testNotWakingFindsItsLine() {
        assertFinds("Won't wake for feeds", ["she isn't waking up", "she doesn't wake up for feeds", "she didn't wake up to eat", "she's too sleepy to eat", "she's very sleepy today"])
        XCTAssertEqual(AskSafety.help(for: "she isn't waking up", stage: toddler), [Guidance.olderCallTheDoctor[0]])
    }

    func testTheOtherSignsInPlainWords() {
        assertFinds("Rectal temperature", ["she's 38.5", "101.2 is that ok", "it says 38,4", "she's 39 C", "102 F", "she has chills"])
        assertFinds("Breathing fast", ["her chest is sucking in", "she's panting", "her nose is flaring"])
        assertFinds("Fewer than 6 wet diapers", [
            "only two wet diapers today", "just 2 wet diapers today", "two wet diapers all day", "her diaper is dry", "her diaper has been dry all night", "her mouth is dry",
            "her pee is dark", "pee is really dark", "she doesn't pee",
        ])
        assertFinds("Forceful or green vomiting", ["she's spitting up green", "green spit up", "spit up is green", "she can't keep anything down", "she isn't keeping milk down"])
        assertFinds("White, red, or black stool", ["pale poop", "her poop looks like chalk", "her poop is clay colored", "her poop is like tar"])
        assertFinds("Crying that can't be settled", ["she's crying nonstop", "she cries non-stop", "I can't get her to stop crying", "nothing calms her", "high pitched cry"])
    }

    /// Shown for everything, the card would stop being read.
    func testOrdinaryQuestionsStillGetNoWarning() {
        for question in ["when did she last eat", "is she eating enough", "how much did she drink yesterday", "should I wake her to eat", "when did she wake up", "her head is 38.5 cm",
                         "she had 100.5 ml", "how many wet diapers yesterday", "does she wake up less at night now", "she doesn't wake up at night anymore", "she stopped crying", "I didn't feed her yet, is it time?",
                         "she put on her pants", "did we miss a feed", "how long was her longest nap", "what did she weigh at 39 weeks", "how much did she weigh when she was born"] {
            XCTAssertEqual(AskSafety.help(for: question, stage: newborn), [], question)
        }
    }

    // MARK: Nothing in the Guide about it

    private func above(_ question: String, ageDays: Int = 60) -> (emergencies: [String], lines: [String]) {
        let emergencies = AskEmergencies.topics(for: question, ageDays: ageDays)
        return (emergencies.map(\.id), AskSafety.aboveTheAnswer(to: question, stage: Guidance.stage(forAgeDays: ageDays), emergencies: emergencies))
    }

    /// The Guide has no line for these, so a phone without the model shows the
    /// whole list and who to call. One with it showed the answer and nothing else.
    func testABabyWhoMayBeHurtOrIllAlwaysGetsWhoToCallAboveTheModelsAnswer() {
        for question in ["she has a rash on her tummy", "she looks pale", "she's not herself", "something is wrong with her",
                         "her eyes rolled back", "she's having a fit", "her cord stump fell off",
                         "she banged her chin", "a pea is stuck in her nose", "she's acting weird", "she has a cough", "she seems weak"] {
            XCTAssertEqual(above(question).lines, [AskSafety.ifWorried], question)
            XCTAssertEqual(above(question).emergencies, [], question)
        }
        // In her first month the AAP has a line for these, and it says to call now.
        for question in ["she looks pale", "she's not herself", "something is wrong with her", "she's acting weird", "she has a cough", "she seems weak"] {
            XCTAssertEqual(above(question, ageDays: 20).emergencies, ["newborn"], question)
            XCTAssertEqual(above(question, ageDays: 20).lines, [], question)
        }
        // These had the general sentence until the Guide had a line for them.
        XCTAssertEqual(above("her soft spot is sunken").lines, [Guidance.callTheDoctor[1]])
        XCTAssertEqual(above("she cries with no tears", ageDays: 600).lines, Guidance.olderCallTheDoctor)
        XCTAssertEqual(above("she cries with no tears", ageDays: 20).lines, [], "a newborn has none yet")
        XCTAssertEqual(above("she got a blood test", ageDays: 20).lines, [])
        XCTAssertEqual(above("she got bleach in her eye").emergencies, ["contact"])
        XCTAssertEqual(above("she went underwater in the tub").emergencies, ["other"])
        // These have lines of their own under Emergencies, so not the general sentence.
        for (question, topic) in [("she had a seizure", "seizure"), ("she fell off the bed", "head"), ("I dropped her", "head"), ("she swallowed a coin", "swallowed"),
                                  ("I gave her too much Tylenol", "poison"), ("I gave her a double dose", "poison")] {
            XCTAssertEqual(above(question).emergencies, [topic], question)
            XCTAssertEqual(above(question).lines, [], question)
        }
        XCTAssertEqual(above("She has a fever", ageDays: 20).lines, AskSafety.help(for: "She has a fever", stage: newborn), "the Guide's own words when it has some")
        for question in ["How is her sleep trending?", "Is she eating enough for her age?", "when did she last have Tylenol", "how much did she sleep yesterday"] {
            for days in [20, 60] {
                XCTAssertEqual(above(question, ageDays: days).lines, [], question)
                XCTAssertEqual(above(question, ageDays: days).emergencies, [], question)
            }
        }
        // Nothing at all for the everyday ones that share a word with a sign.
        for question in ["she cries when I put her down", "her feet are cold", "she has a diaper rash", "she sneezes a lot"] {
            for days in [20, 60, 400] {
                XCTAssertEqual(above(question, ageDays: days).lines, [], question)
                XCTAssertEqual(above(question, ageDays: days).emergencies, [], question)
            }
        }
    }
}
