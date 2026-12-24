import XCTest
@testable import Mina

/// What a parent types when something has just happened, and the everyday
/// questions with the same words in them.
final class AskEmergenciesTests: XCTestCase {
    private func topics(_ question: String) -> [String] { AskEmergencies.topics(for: question).map(\.id) }

    private func assertFinds(_ topic: String, _ questions: [String], file: StaticString = #filePath, row: UInt = #line) {
        for question in questions { XCTAssertTrue(topics(question).contains(topic), "\(question): \(topics(question))", file: file, line: row) }
    }

    func testTroubleBreathingAndBlueLips() {
        assertFinds("breathing", [
            "she's not breathing", "she isn\u{2019}t breathing right", "she stopped breathing", "she can't breathe", "she's struggling to breathe", "trouble breathing", "she has a hard time breathing",
            "her breathing stopped for a bit", "she's breathing hard", "she's gasping", "she's choking", "she choked on a grape", "why are her lips blue", "blue lips", "her face went purple",
            "she's turning blue", "she turned a bit gray", "she looks blue", "something is stuck in her throat", "she can't catch her breath",
        ])
    }

    func testSeizures() {
        assertFinds("seizure", ["she had a seizure", "is this a seizure", "she's seizing", "she's having convulsions", "her arms and legs are jerking", "jerking her arms", "she's shaking and won't stop", "febrile seizure"])
    }

    func testNotWakingAndNotResponding() {
        assertFinds("unresponsive", [
            "She's hard to wake", "I can't wake her", "she won't wake up", "I can't get her to wake up", "she isn't waking up", "she's unresponsive", "she's not responding", "she isn't responding to me",
            "she's unconscious", "she passed out", "she fainted", "she's limp", "she seems floppy", "she's very hard to wake up", "she's not moving",
            "she will not wake up", "she doesn't wake up when I touch her",
        ])
    }

    func testFallsAndHeads() {
        assertFinds("head", [
            "she fell off the bed", "she fell", "she fell off the changing table", "she fell out of her crib", "she fell down the stairs", "she just fell on the floor", "she rolled off the couch", "she had a bad fall",
            "she hit her head", "she bumped her head on the table", "her head hit the floor", "bump on her head after a fall", "head injury", "I dropped her", "I dropped the baby", "my husband dropped her on the floor",
            "does she have a concussion", "what if she falls off the bed", "Mina fell off the sofa", "I dropped her off the bed", "she fell from her highchair", "she fell in the tub", "she got hit in the head with a ball", "a book fell on her head",
        ])
    }

    func testSwallowedObjects() {
        assertFinds("battery", ["she swallowed a battery", "I think she ate a button battery", "there's a battery stuck in her nose", "she put a battery in her mouth while playing", "I can't find a button battery", "swallowed something"])
        assertFinds("swallowed", ["she swallowed a coin", "she swallowed a magnet", "I think she ate a magnet", "she swallowed part of a toy", "she swallowed a small plastic thing", "she ate a bead", "she swallowed a pin",
                                  "she swallowed a water bead", "she swallowed something", "she had a bead and I think she swallowed it"])
    }

    func testPoisonsAndMedicine() {
        assertFinds("poison", [
            "she swallowed bleach", "she drank dish soap", "she ate a laundry pod", "she got into the cleaning products", "she swallowed my pill", "she ate a cigarette", "she swallowed a tablet", "she swallowed something",
            "what's the number for poison control", "she got into the medicine", "I gave her too much Tylenol", "I gave her a double dose", "I gave her the wrong medicine", "I gave her the wrong dose", "overdose",
            "we both gave her Tylenol", "I gave her the medicine twice", "I gave her Motrin too soon", "she had her brother's medicine", "I gave her adult ibuprofen", "she took my pills",
            "she drank the Tylenol", "she drank half a bottle of ibuprofen", "she ate a whole bottle of vitamins", "she swallowed toothpaste", "she drank my wine", "I gave her 10 times the dose", "I gave her 5 ml of Tylenol instead of 2.5",
        ])
    }

    func testBurns() {
        assertFinds("burn", ["she burned her hand", "she got burned on the stove", "she has a burn", "I spilled hot coffee on her", "she touched the hot iron", "she was scalded", "she got an electric shock"])
    }

    /// Shown for everything, the card would stop being read.
    func testEverydayQuestionsBringUpNothing() {
        for question in [
            "she fell asleep", "she fell right asleep at 7", "how long since she fell asleep", "what time did she fall asleep", "she fell asleep on the breast", "is she falling behind", "her weight fell this week",
            "her milk intake fell", "she fell off her growth curve", "she keeps falling off the breast", "her cord fell off", "her pacifier fell out", "food falls out of her mouth", "is this the fall schedule",
            "she swallowed her milk", "is she swallowing when nursing", "she swallows a lot of air", "she ate something new today", "she ate a quarter of the bowl", "how much medicine did she have", "when did she last have Tylenol",
            "when is her next dose of medicine", "vitamin drops twice a day", "did she have her vitamins today", "she took her drops and pooped twice", "I had a cigarette before she ate", "can I give Motrin instead of Tylenol",
            "she had food poisoning last week", "are grapes a choking hazard", "is she breathing through her nose", "trouble breastfeeding", "her eyes are turning blue", "she's wearing blue", "she looks at the blue ball",
            "her poop looks gray", "her legs jerk in her sleep", "she shakes her rattle", "she doesn't wake up at night anymore", "she's not waking up every hour now", "she can't sleep and will wake at 5",
            "should I wake her to eat", "she doesn't respond to her name", "how do I dress a baby with a floppy hat", "she isn't moving her bowels", "her head circumference hit the 50th percentile", "she lies on her head",
            "she dropped her nap", "she dropped her bottle", "I dropped her off at daycare", "we're burning through diapers", "how many calories does nursing burn", "is the bath water too hot", "the monitor battery is dead",
            "I got a new battery for the scale", "is there a magnet on the fridge chart", "she played with a toy", "how is her sleep trending", "is she eating enough",
            "Penny swallowed her milk", "she has little bumps on her forehead", "she hit a milestone, her head control is great", "she drank her Tylenol", "she ate iron fortified cereal", "I gave her 4 oz instead of 3",
            "I take pills, can she still eat", "she didn't wake up last night", "her weight fell below average",
        ] {
            XCTAssertEqual(topics(question), [], question)
        }
    }

    func testEveryTopicCanBeReached() {
        let questions = ["not breathing", "seizure", "can't wake her", "she hit her head", "swallowed a battery", "swallowed a magnet", "poison", "she got burned"]
        XCTAssertEqual(Set(questions.flatMap(topics)), Set(Emergencies.topics.map(\.id)))
    }

    /// Two at once: breathing before the fall, whatever she typed first.
    func testTheMostUrgentComesFirst() {
        XCTAssertEqual(topics("she fell and isn't breathing"), ["breathing", "head"])
    }

    // MARK: Without the model

    func testWithoutTheModelTheEmergencysOwnLinesAreTheAnswer() {
        for days in [20, 200, 900] {
            let stage = Guidance.stage(forAgeDays: days)
            let battery = AskSafety.guideReply(for: "she swallowed a battery", stage: stage)
            XCTAssertEqual(battery.emergencies.map(\.id), ["battery"])
            XCTAssertTrue(battery.help.isEmpty && battery.list.isEmpty, "nothing else to read first")
            XCTAssertTrue(battery.text.contains(Emergencies.ifInDanger))
            XCTAssertFalse(battery.text.contains("if it can't wait"), "a general sentence would take back “now”")
            // The Guide's own lines still follow where it has some.
            let blue = AskSafety.guideReply(for: "her lips are blue", stage: stage)
            XCTAssertEqual(blue.emergencies.map(\.id), ["breathing"])
            XCTAssertEqual(blue.help, AskSafety.help(for: "her lips are blue", stage: stage))
            XCTAssertFalse(blue.help.isEmpty)
        }
        XCTAssertEqual(AskSafety.guideReply(for: "asdf", stage: nil).emergencies.map(\.id), [])
    }

    /// A parent at the end of their rope gets the hotline and who to call for her.
    func testAParentInTroubleStillGetsHerLines() {
        let question = "I can't do this anymore, she's not breathing", found = AskDevelopment.find(for: question, birthDate: nil)
        let reply = AskSafety.guideReply(for: question, stage: nil, development: found)
        XCTAssertEqual(reply.emergencies.map(\.id), ["breathing"])
        XCTAssertEqual(reply.notes.map(\.id), ["parents"])
    }

    // MARK: With the model

    /// Two of these aren't among the words for ill or hurt that keep play out of an answer.
    func testNoGamesUnderAnEmergency() {
        for question in ["she ate a laundry pod while playing", "we both gave her Tylenol, how do I help her learn", "she fell while learning to walk"] {
            XCTAssertFalse(topics(question).isEmpty, question)
            XCTAssertNil(AskDevelopment.find(for: question, birthDate: Date(timeIntervalSinceNow: -300 * 86_400)), question)
        }
    }

    func testTheModelIsToldNotToTalkHerParentOutOfIt() {
        let emergency = AskContext.prompt(data: "none", after: [], emergency: true)
        XCTAssertTrue(emergency.contains("Never say that she is fine, that it can wait"))
        XCTAssertFalse(AskContext.prompt(data: "none", after: []).contains(AskContext.emergencyRules))
    }
}
