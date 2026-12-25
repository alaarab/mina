import XCTest
@testable import Mina

/// What a parent types when something has just happened, and the everyday
/// questions with the same words in them.
final class AskEmergenciesTests: XCTestCase {
    private func topics(_ question: String, ageDays: Int? = 200) -> [String] { AskEmergencies.topics(for: question, ageDays: ageDays).map(\.id) }

    private func assertFinds(_ topic: String, _ questions: [String], file: StaticString = #filePath, row: UInt = #line) {
        for question in questions {
            for days in [20, 200] { XCTAssertTrue(topics(question, ageDays: days).contains(topic), "\(question), \(days) days: \(topics(question, ageDays: days))", file: file, line: row) }
        }
    }

    /// What is shown of a long list: the lines about what was asked.
    private func lines(_ topic: String, _ question: String, ageDays: Int?) -> String {
        AskEmergencies.topics(for: question, ageDays: ageDays).first { $0.id == topic }?.aloud.joined(separator: " ") ?? ""
    }

    private func assertShows(_ line: String, of topic: String, for questions: [String], ageDays: Int? = 20, file: StaticString = #filePath, row: UInt = #line) {
        for question in questions {
            XCTAssertTrue(lines(topic, question, ageDays: ageDays).contains(line), "\(question): \(lines(topic, question, ageDays: ageDays))", file: file, line: row)
        }
    }

    // MARK: Her first month

    /// In the words of the page's lines, and a tired parent's.
    func testSignsOfIllnessInHerFirstMonth() {
        let expected: [(line: String, questions: [String])] = [
            ("If how she looks or acts changes", ["she's not herself", "something is wrong with her", "she's acting weird", "she looks off", "she seems a little different today", "she's out of it"]),
            ("moan or grunt with each breath", ["she's grunting", "she grunts with every breath", "she's moaning when she breathes"]),
            ("very weak", ["she's very weak", "she seems weak"]),
            ("Her vomit is green", ["her vomit is green", "she threw up green stuff", "she's spitting up green", "green vomit"]),
            ("She's floppy, or moves less", ["she's floppy", "she feels limp", "she's moving less than usual", "she's not moving much", "she isn't moving as much today", "she's less active", "she hardly moves", "she's like a rag doll"]),
            ("Her suck is weak", ["her suck is weak", "she has a weak suck", "she can't suck", "she isn't sucking well", "she stopped sucking after a minute", "poor latch"]),
            ("Her cry has changed", ["her cry is weak", "she has a weak cry", "her cry sounds strange", "weird cry", "high pitched cry", "her cry sounds different today"]),
            ("any sign of illness", ["she's coughing", "she has a cough", "she has diarrhea", "she threw up twice", "she's vomiting", "I think she's sick", "is she ill", "she has a cold", "she caught a virus"]),
            ("she has to be woken for feeds", ["I have to wake her for every feed", "she has to be woken to eat", "she won't wake up to eat", "she isn't finishing her bottles", "she can't finish her feeds", "she won't eat", "she stopped eating", "she isn't feeding well", "she's eating less than usual"]),
            ("She sweats during feeds", ["she sweats when she eats", "she's sweating while nursing", "she gets sweaty during feeds"]),
            ("sleeps more than normal", ["she sleeps a lot today", "she's sleeping more than usual", "she slept all day", "she's sleeping all the time", "why does she sleep so much", "she's very sleepy", "she's sleepier than yesterday", "she can't stay awake", "all she does is sleep", "she barely wakes up", "I can't keep her awake to feed", "she sleeps 20 hours a day"]),
            ("Her arms or legs look pale, blue or gray", ["her feet are blue", "her hands look blue", "she has blue hands and feet", "her legs are gray", "her fingers look purple", "she looks pale", "why is she so pale", "her skin is mottled"]),
            ("soft spot on top of her head looks swollen", ["her soft spot is swollen", "her soft spot is bulging", "bulging fontanelle", "her soft spot looks puffy"]),
            ("Don't give her any fever medicine", ["she has a fever", "she's 38.5", "can I give her Tylenol for a fever", "she feels hot"]),
            ("below 96.8°F (36.0°C)", ["her temperature is low", "her temp is 96.2", "she's 35.8 C", "her temperature dropped", "she feels cold", "her temp is 95"]),
        ]
        for (line, questions) in expected {
            assertShows(line, of: "newborn", for: questions)
            assertShows("Call 911 if: She can't be woken.", of: "newborn", for: questions)
        }
        let all = expected.map(\.line).joined(), pediatrician = Emergencies.topics.first { $0.id == "newborn" }?.groups.last?.lines ?? []
        XCTAssertTrue(all.contains("woken for feeds") && pediatrician.count == 6, "a new line needs its own words here")
    }

    /// Fifteen lines at 3 AM would hide the one that was asked about.
    func testOnlyTheLinesAboutWhatWasAskedAreShown() {
        let sleepy = lines("newborn", "she sleeps a lot today", ageDays: 6)
        XCTAssertFalse(sleepy.contains("vomit") || sleepy.contains("fever") || sleepy.contains("emergency department"), sleepy)
        let eye = lines("contact", "she got bleach in her eye", ageDays: 400)
        XCTAssertTrue(eye.contains("Call 911 if: She's unconscious") && eye.contains("hold the eyelid open") && !eye.contains("lukewarm") && !eye.contains("fresh air"), eye)
        let bleeding = lines("other", "she's bleeding and it won't stop", ageDays: 400)
        XCTAssertEqual(bleeding, "Other reasons to call 911. Call 911 if: She's bleeding and you can't stop it.")
    }

    /// Later these are a growing child's good night, a cold and a cool room.
    func testTheyAreForHerFirstMonthOnly() {
        for question in ["she sleeps a lot today", "she has a cough", "she isn't finishing her bottles", "she's grunting", "her temp is 96.2"] {
            XCTAssertEqual(topics(question, ageDays: 30), ["newborn"], question)
            XCTAssertEqual(topics(question, ageDays: nil), ["newborn"], "\(question): no birthday yet")
            for days in [31, 200, 900] { XCTAssertEqual(topics(question, ageDays: days), [], question) }
        }
        // The page with the lips and the skin is for every age; the one for newborns has arms and legs of its own.
        XCTAssertEqual(topics("her feet are blue", ageDays: 6), ["newborn"])
        XCTAssertEqual(topics("her feet are blue", ageDays: 60), ["breathing"])
        XCTAssertEqual(topics("her lips are blue", ageDays: 6), ["breathing"])
    }

    // MARK: Whatever her age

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
            "we were in a car accident", "she was in a car crash",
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
        assertFinds("burn", ["she burned her hand", "she got burned on the stove", "she has a burn", "I spilled hot coffee on her", "she touched the hot iron", "she was scalded", "she got an electric shock", "her burn is blistering", "there was a fire in the house and the room was on fire", "she breathed in smoke"])
    }

    func testPoisonThatDidntGoInHerMouth() {
        for days in [20, 400] {
            assertShows("In her eye: hold the eyelid open", of: "contact", for: ["she got bleach in her eye", "cleaner got in her eyes", "hand sanitizer in her eye", "she sprayed cleaner in her eyes", "chemical in her eye", "she rubbed her eye with detergent on her hand"], ageDays: days)
            assertShows("On her skin: take off her clothes", of: "contact", for: ["I spilled bleach on her", "she has drain cleaner on her hands", "bleach on her skin", "chemicals on her arm", "she touched bleach", "she got gasoline all over her"], ageDays: days)
            assertShows("Poisonous fumes: take her outside", of: "contact", for: ["she breathed in fumes", "bleach fumes", "carbon monoxide alarm", "there's a gas leak", "I mixed bleach and ammonia", "she inhaled cleaning spray"], ageDays: days)
        }
        XCTAssertEqual(topics("she got bleach in her eye"), ["contact"])
    }

    func testTheOtherReasonsToCall911() {
        for days in [20, 400] {
            assertShows("She's bleeding and you can't stop it.", of: "other", for: ["she's bleeding a lot", "the bleeding won't stop", "I can't stop the bleeding", "her cut is bleeding", "her nosebleed won't stop", "she's losing a lot of blood", "there's blood everywhere", "she's bleeding"], ageDays: days)
            assertShows("She has a serious allergic reaction.", of: "other", for: ["she's having an allergic reaction", "is this an allergic reaction to peanuts", "her face is swelling", "her lips are swollen", "her tongue is swelling up", "she has hives", "anaphylaxis"], ageDays: days)
            assertShows("She's found unresponsive after being underwater.", of: "other", for: ["she went underwater in the tub", "she was under water", "she almost drowned", "her head went under the water", "she slipped under in the bath", "she fell in the pool", "I found her face down in the tub"], ageDays: days)
            assertShows("She vomits blood, or has a lot of blood in her stool.", of: "other", for: ["she threw up blood", "she's vomiting blood", "there's blood in her vomit", "a lot of blood in her poop", "her diaper is full of blood", "her poop is all blood", "she's pooping blood", "blood when she throws up"], ageDays: days)
            assertShows("She's very dehydrated", of: "other", for: ["is she dehydrated", "signs of dehydration", "her eyes are sunken", "sunken eyes", "she hasn't peed all day", "no wet diapers today", "she hasn't peed in 10 hours"], ageDays: days)
            assertShows("purple or red rash that comes on or spreads fast", of: "other", for: ["her rash is spreading", "she has a purple rash", "purple spots on her legs", "a rash came up suddenly", "she has a stiff neck", "her neck is stiff", "is it meningitis"], ageDays: days)
        }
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
            "she cries when I put her down", "her feet are cold", "her hands are cold", "she has a diaper rash", "what helps with diaper rash", "how much did she sleep yesterday", "is she sleeping enough", "she doesn't sleep much",
            "she's not sleeping a lot", "is she too hot at night", "is she warm enough", "what temperature should her room be", "how warm should the bath be", "she wears blue socks on her feet", "shampoo got in her eyes", "she got soap in her eye",
            "I put lotion on her skin", "is this detergent ok for her clothes", "she sucks on her hands", "she won't suck on her pacifier", "how long do newborns cry", "why does she cry in the evening", "she grunts when she poops",
            "do I have to wake her to eat", "should I wake her for a feed at night", "she didn't finish her bottle, can I save it", "I'm so tired", "I'm sick, can I still nurse", "I have a cold, can I breastfeed", "my nipples are bleeding",
            "her neck is weak when I hold her", "her poop is pale yellow", "she sneezes a lot", "she has the hiccups", "she spits up after every feed", "she cries without tears", "when will she see colors", "does she need a sweater",
            "how many wet diapers did she have today", "when did she last pee", "she smiled at me", "when does the soft spot close", "how do I start allergens", "is she allergic to milk", "can she go under water at swim class", "she loves going underwater", "swimming lessons under water", "she only eats blood oranges", "how do I prevent dehydration in summer",
            "is it safe to use disinfectant on her high chair", "can she use hand sanitizer on her hands", "can I use bleach on her bottles", "what cleaner is safe for her toys", "she sleeps on me all day", "she looks so different from her sister",
            "her poop looks different", "she slept a lot better last night", "she sleeps so much better now", "is she sleeping more this week", "she has a different cry when she's hungry",
        ] {
            for days in [6, 20, 200, 900] { XCTAssertEqual(topics(question, ageDays: days), [], "\(question), \(days) days") }
        }
    }

    func testEveryTopicCanBeReached() {
        let questions = ["not breathing", "seizure", "can't wake her", "she hit her head", "swallowed a battery", "swallowed a magnet", "poison", "bleach in her eye", "she got burned", "she's bleeding", "she sleeps a lot today",
                         "a bead up her nose", "sand in her eye", "a dog bit her", "her finger got slammed in the door", "she won't use her arm"]
        XCTAssertEqual(Set(questions.flatMap { topics($0, ageDays: 20) }), Set(Emergencies.topics.map(\.id)))
    }

    /// Two at once: breathing before the fall, whatever she typed first.
    func testTheMostUrgentComesFirst() {
        for days in [20, 200] { XCTAssertEqual(topics("she fell and isn't breathing", ageDays: days), ["breathing", "head"]) }
        XCTAssertEqual(topics("she's vomiting blood", ageDays: 20), ["other", "newborn"], "911 before her pediatrician")
    }

    /// One line of a list can be the only one that matched, and she may be ill without being that ill.
    func testOneOtherReasonDoesntStandAlone() {
        let question = "she went underwater in the tub"
        XCTAssertEqual(AskSafety.aboveTheAnswer(to: question, stage: newborn, emergencies: AskEmergencies.topics(for: question, ageDays: 20)), [Emergencies.ifInDanger])
        XCTAssertTrue(AskSafety.guideReply(for: question, stage: newborn).text.contains(Emergencies.ifInDanger))
    }

    // MARK: Without the model

    private let newborn = Guidance.stage(forAgeDays: 28)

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
        XCTAssertEqual(AskSafety.guideReply(for: "she sleeps a lot today", stage: newborn, ageDays: 29).emergencies.map(\.id), ["newborn"], "month 2 in the Guide begins two days early")
        XCTAssertEqual(AskSafety.guideReply(for: "she sleeps a lot today", stage: newborn).emergencies.map(\.id), ["newborn"])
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
