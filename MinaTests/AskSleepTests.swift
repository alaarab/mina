import XCTest
@testable import Mina

/// Ask has the Guide's lines on safe sleep above its answer.
final class AskSleepTests: XCTestCase {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 15, hour: 12))!
    private func born(_ months: Int) -> Date { Calendar.current.date(byAdding: .month, value: -months, to: now)! }
    private func asked(_ question: String, months: Int = 3) -> [String] { AskSleep.lines(for: question, birthDate: born(months), on: now) }

    func testAskHasTheLinesForWhatItIsAsked() {
        let bed = [Guidance.herOwnBed, Guidance.neverOnASofa]
        for (question, lines) in [
            ("can she sleep in her swing", [Guidance.outOfHerSeat]), ("she fell asleep in the car seat, should I leave her", [Guidance.outOfHerSeat]), ("is it safe for her to nap in the stroller?", [Guidance.outOfHerSeat]),
            ("can she sleep in a bouncer", [Guidance.bareCrib, Guidance.outOfHerSeat]),
            ("is it ok if she sleeps on her tummy", [Guidance.onHerBack]), ("Can Mia sleep on her side?", [Guidance.onHerBack]), ("is belly sleeping bad", [Guidance.onHerBack]),
            ("should I wake her if she rolled over", [Guidance.onHerBack, Guidance.stopSwaddling]), ("she rolls onto her tummy in her crib", [Guidance.onHerBack, Guidance.stopSwaddling]),
            ("can she have a blanket", [Guidance.bareCrib, Guidance.notTooWarm]), ("when can she sleep with a pillow", [Guidance.bareCrib, Guidance.notTooWarm]), ("is a stuffed animal in the crib ok", [Guidance.bareCrib, Guidance.notTooWarm]),
            ("what can I put in her crib", [Guidance.bareCrib]), ("can I prop her up to sleep, she has reflux", [Guidance.onHerBack, Guidance.bareCrib]),
            ("co-sleeping", bed), ("is bed sharing ok", bed), ("can she sleep with us", bed), ("is it safe if she sleeps in our bed?", bed), ("I keep falling asleep while nursing her", bed), ("she only sleeps on my chest", bed),
            ("when can she sleep in her own room", [Guidance.herOwnBed]),
            ("can she nap on the couch", [Guidance.bareCrib, Guidance.neverOnASofa]),
            ("when do I stop swaddling", [Guidance.stopSwaddling]), ("can i still swaddle her", [Guidance.stopSwaddling]),
            ("should she wear a hat to sleep", [Guidance.notTooWarm]), ("are weighted sleep sacks safe", [Guidance.notTooWarm]),
            ("what should she wear to bed", [Guidance.notTooWarm]), ("my husband sleeps with her on his chest", bed), ("she'll only sleep in my arms", bed),
            ("is it bad if I vape outside", [Guidance.noSmoke]),
            ("How do I prevent SIDS?", Guidance.safeSleep), ("what is safe sleep", Guidance.safeSleep), ("where should she sleep", Guidance.safeSleep),
        ] { XCTAssertEqual(asked(question), lines, question) }
    }

    func testAskSaysNothingOfThemOtherwise() {
        for question in ["How did Mia sleep last night?", "when is her next nap", "how long was her longest stretch", "how many times did she wake up", "how much tummy time did she do today", "how long can she be on her tummy", "can she play in the swing",
                         "when will she roll over", "did she nurse on the left side", "how do I get her to sleep through the night", "why does she fight naps", "is she sleeping enough", "does she like her car seat", "what should she weigh", "I hid a toy under a blanket",
                         "do I need a smoke detector", "she falls asleep while nursing", "when did she fall asleep"] {
            XCTAssertEqual(asked(question), [], question)
        }
    }

    /// "All these recommendations are for babies up to 1 year of age."
    func testUntilHerFirstBirthday() {
        XCTAssertEqual(asked("can she have a blanket", months: 11), [Guidance.bareCrib, Guidance.notTooWarm])
        XCTAssertEqual(asked("can she have a blanket", months: 12), [])
        XCTAssertFalse(AskSleep.lines(for: "can she have a blanket", birthDate: nil, on: now).isEmpty, "she may be a newborn")
    }

    /// A line that says what makes her hot must not stand next to a fever.
    func testClothesDontExplainAFever() {
        XCTAssertFalse(asked("she has a fever, should she wear pajamas to bed").contains(Guidance.notTooWarm))
        XCTAssertFalse(asked("she feels hot, take off the sleep sack?").contains(Guidance.notTooWarm))
    }

    func testWithoutTheModelTheGuideAnswers() {
        let stage = Guidance.stage(forAgeDays: 90), question = "can she sleep in her swing"
        let reply = AskSafety.guideReply(for: question, stage: stage, ageDays: 90, sleep: asked(question), in: .unitedStates)
        XCTAssertTrue(reply.list.isEmpty)
        XCTAssertFalse(reply.text.contains("Nothing on"))
        XCTAssertTrue(reply.text.contains(AskSafety.ifWorried))
        XCTAssertFalse(AskSafety.guideReply(for: question, stage: stage, ageDays: 90, in: .unitedStates).list.isEmpty, "nothing was found")
    }

    /// The questions here are no emergencies, and what is one stays one.
    func testEmergenciesStayAsTheyWere() {
        for question in ["can she sleep in her swing", "is it ok if she sleeps on her tummy", "can she have a blanket", "should I wake her if she rolled over", "co-sleeping", "when do I stop swaddling"] {
            XCTAssertTrue(AskEmergencies.topics(for: question, ageDays: 90, in: .unitedStates).isEmpty, question)
        }
        XCTAssertFalse(AskEmergencies.topics(for: "I found her face down in her crib and she's not breathing", ageDays: 90, in: .unitedStates).isEmpty)
    }

    /// "Babies will not choke when they're on their backs" is what a parent asking this needs.
    func testBesideAnEmergencyOnlyWhatWasAsked() {
        let back = "will she choke if she sleeps on her back"
        XCTAssertFalse(AskEmergencies.topics(for: back, ageDays: 90, in: .unitedStates).isEmpty)
        XCTAssertEqual(AskSleep.lines(for: back, birthDate: born(3), isEmergency: true, on: now), [Guidance.onHerBack])
        XCTAssertEqual(AskSleep.lines(for: "She slept in our bed and she isn't breathing", birthDate: born(3), isEmergency: true, on: now), [])
    }

    func testTheModelIsToldToo() {
        let turns = [("one", "1"), ("two", "2"), ("three", "3")].map { (question: $0.0, answer: $0.1) }
        XCTAssertTrue(AskContext.prompt(data: "", after: [], sleep: true).contains(AskContext.sleepRules))
        XCTAssertFalse(AskContext.prompt(data: "", after: []).contains(AskContext.sleepRules))
        let full = AskContext.prompt(data: "", after: turns, sleep: true)
        XCTAssertTrue(full.contains("three") && full.contains("two") && !full.contains("Parent: one"), "one turn makes room for the rules")
        XCTAssertFalse(AskContext.prompt(data: "", after: turns, emergency: true, food: true, sleep: true).contains("EARLIER"))
    }

    /// What it takes the place of is always longer than the rules, so whatever fits without them fits with them.
    func testTheRulesFitInTheTurnTheyReplace() {
        let essay = String(repeating: "She was fussy after the bottle and again at bath time. ", count: 200)
        let turns = Array(repeating: (question: essay, answer: essay), count: 3)
        for (emergency, food) in [(false, false), (true, false), (false, true), (true, true)] {
            XCTAssertLessThan(AskContext.prompt(data: "", after: turns, emergency: emergency, food: food, sleep: true).count, AskContext.prompt(data: "", after: turns, emergency: emergency, food: food).count)
        }
    }
}
