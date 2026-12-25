import XCTest
@testable import Mina

/// Two questions with a warning sign's words that are about no emergency, as long
/// as they are all that is said. With anything more, the card stays.
final class AskWholePhraseTests: XCTestCase {
    private func topics(_ question: String, _ ageDays: Int = 12) -> [String] { AskEmergencies.topics(for: question, ageDays: ageDays).map(\.id) }

    /// Had "Hit her head, or a fall", for "fell" and "with her on".
    func testFallingAsleepWithHerIsNoFall() {
        for question in ["I fell asleep with her on the couch", "i fell asleep with her on the couch last night", "I fell asleep with her in my arms", "I fell asleep holding her",
                         "my husband fell asleep with her on his chest", "I fell asleep nursing her in bed", "I fell asleep with her on the couch, is that dangerous?", "We fell asleep with the baby on the sofa again"] {
            for ageDays in [12, 95] { XCTAssertEqual(topics(question, ageDays), [], "\(question), \(ageDays) days") }
            XCTAssertTrue(AskSleep.lines(for: question, birthDate: nil).contains(Guidance.neverOnASofa), "\(question): what is worth knowing about it")
        }
    }

    func testAFallWhileTheyWereAsleepIsOne() {
        for question in ["I fell asleep with her on the couch and she fell", "I fell asleep with her on the couch and she rolled off", "I fell asleep holding her and dropped her",
                         "I fell asleep with her on the couch and she's on the floor", "i fell asleep holding her and she hit her head", "I fell holding her", "I fell with her in my arms",
                         "my husband fell down the stairs carrying her", "I fell asleep with her on the couch and now she has a bump on her head", "I fell asleep with her on me and woke up and she was on the floor"] {
            XCTAssertTrue(topics(question).contains("head"), "\(question): \(topics(question))")
        }
    }

    /// Had "Signs she's ill, in her first month": the card for a baby who refuses to eat.
    func testHowLongSheCanGoWithoutAFeedIsAQuestion() {
        for question in ["how long can she go without eating", "How long can she go without eating?", "how long can a newborn go without eating", "how long should she go without a feed at night",
                         "how long can she sleep without eating", "how long can my baby go without milk"] {
            XCTAssertEqual(topics(question), [], question)
            XCTAssertTrue(AskSafety.help(for: question, stage: Guidance.stage(forAgeDays: 12)).contains { $0.contains("4 hours") }, "\(question): when to wake her for one")
        }
    }

    func testNotEatingIsStillASignInANewborn() {
        for question in ["she has gone 8 hours without eating", "how long can she go without eating, she won't wake up", "how long can she go without eating before I call", "she won't eat, how long can she go without eating",
                         "she slept 8 hours without a feed", "how long can she go without eating she has a fever", "she's going 7 hours without eating\nhow long can she go without eating"] {
            XCTAssertTrue(topics(question).contains("newborn"), "\(question): \(topics(question))")
        }
    }
}
