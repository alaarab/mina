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
        assertFinds("After day 5, fewer than 6 wet diapers", [
            "only two wet diapers today", "just 2 wet diapers today", "two wet diapers all day", "her diaper is dry", "her diaper has been dry all night", "her mouth is dry",
            "her pee is dark", "pee is really dark", "she doesn't pee", "hasn't peed all day", "she hasn't peed in 9 hours", "no wet diaper for 8 hours",
        ])
        assertFinds("Yellow skin", ["her eyes are yellow", "the whites of her eyes look yellow", "her legs are yellow", "yellow arms", "yellow belly", "she looks yellow", "she was yellow the day she was born", "is this jaundice"])
        // Each finds its own line, not one that only mentions it.
        XCTAssertEqual(AskSafety.help(for: "her poop looks grey", stage: newborn), [Guidance.callTheDoctor[7]])
        XCTAssertEqual(AskSafety.help(for: "she's hard to wake", stage: newborn), [Guidance.callTheDoctor[2]])
        assertFinds("Forceful or green vomiting", ["she's spitting up green", "green spit up", "spit up is green", "she can't keep anything down", "she isn't keeping milk down"])
        assertFinds("White, light gray, red, or black", ["poop is gray", "her poop looks grey", "light gray stool", "pale poop", "her poop looks like chalk", "her poop is clay colored", "her poop is like tar"])
        assertFinds("Nonstop crying", ["crying for 3 hours", "she has been crying for 3 hours", "she's cried for two hours", "she's crying nonstop", "she cries non-stop", "I can't get her to stop crying", "nothing calms her", "high pitched cry"])
    }

    /// Shown for everything, the card would stop being read.
    func testOrdinaryQuestionsStillGetNoWarning() {
        for question in ["when did she last eat", "is she eating enough", "how much did she drink yesterday", "should I wake her to eat", "when did she wake up", "her head is 38.5 cm",
                         "she had 100.5 ml", "how many wet diapers yesterday", "does she wake up less at night now", "she doesn't wake up at night anymore", "she stopped crying", "I didn't feed her yet, is it time?",
                         "she put on her pants", "did we miss a feed", "how long was her longest nap", "what did she weigh at 39 weeks", "how much did she weigh when she was born"] {
            XCTAssertEqual(AskSafety.help(for: question, stage: newborn), [], question)
        }
    }

    /// What decides how fast to act is in the words, not left to a parent to guess.
    func testTheLinesSayHowMuchIsTooMuch() {
        let lines = Guidance.callTheDoctor
        XCTAssertTrue(lines[0].hasSuffix("Don't give her fever medicine before she's been seen."))
        XCTAssertTrue(lines[1].contains("no urine in more than 8 hours") && lines[1].hasPrefix("After day 5, "), "a two-day-old has one or two a day")
        for sign in ["arms or legs", "whites of her eyes", "first 24 hours", "feeds poorly or is hard to wake: emergency department now"] { XCTAssertTrue(lines[6].contains(sign), sign) }
        XCTAssertTrue(lines[7].contains("not dark green"))
        XCTAssertTrue(lines[8].contains("more than 2 hours"))
        for line in lines + Guidance.olderCallTheDoctor { XCTAssertTrue(line.contains("call") || line.contains("Call"), line) }
        XCTAssertTrue(Guidance.olderCallTheDoctor[1].contains("8 hours"))
    }

    /// The medicine is what a parent has at home, and at nine weeks the Guide's line is the only one Ask has.
    func testAFeverUnderTwelveWeeksSaysToHoldTheMedicine() {
        for days in [3, 20, 40, 60, 83] {
            for question in ["she has a fever", "can I give her Tylenol for her fever", "she's 38.5"] {
                XCTAssertTrue(AskSafety.help(for: question, stage: Guidance.stage(forAgeDays: days)).contains { $0.contains("Don't give her fever medicine before she's been seen.") }, "\(question), \(days) days")
            }
        }
    }

    /// The model reads a shorter form. It has to say the same: the same numbers, and the same call for each line.
    func testTheModelReadsTheSameNumbersAndCalls() {
        XCTAssertEqual(AskContext.inBrief.count, Guidance.callTheDoctor.count)
        func numbers(_ text: String) -> Set<String> {
            Set(text.components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")) }.filter { !$0.isEmpty })
        }
        func calls(_ text: String) -> Set<String> {
            var calls: Set<String> = []
            if text.contains("911") { calls.insert("911") }
            if text.contains("pediatrician") { calls.insert("pediatrician") }
            if text.contains("emergency department") || text.contains("ER now") { calls.insert("ER") }
            if text.contains("right away, day or night") { calls.insert("right away") }
            return calls
        }
        for (short, full) in zip(AskContext.inBrief, Guidance.callTheDoctor) {
            XCTAssertEqual(numbers(short), numbers(full), full)
            XCTAssertEqual(calls(short), calls(full), full)
            XCTAssertFalse(calls(full).isEmpty, full)
            XCTAssertLessThan(short.count, full.count)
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
                         "her cord stump fell off",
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
        XCTAssertEqual(above("she cries with no tears", ageDays: 600).lines, Array(Guidance.olderCallTheDoctor.prefix(2)), "not the one about crying for hours")
        XCTAssertEqual(above("she won't stop screaming", ageDays: 600).lines, [Guidance.olderCallTheDoctor[2]])
        XCTAssertEqual(above("she cries with no tears", ageDays: 20).lines, [AskSafety.ifWorried], "a newborn has none yet, so not the line about dehydration")
        XCTAssertEqual(above("she got a blood test", ageDays: 20).lines, [])
        XCTAssertEqual(above("she got bleach in her eye").emergencies, ["contact"])
        XCTAssertEqual(above("she went underwater in the tub").emergencies, ["other"])
        // These have lines of their own under Emergencies, so not the general sentence.
        for (question, topic) in [("she had a seizure", "seizure"), ("her eyes rolled back", "seizure"), ("she's having a fit", "seizure"), ("she fell off the bed", "head"), ("I dropped her", "head"), ("she swallowed a coin", "swallowed"),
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
