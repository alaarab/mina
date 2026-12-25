import XCTest
@testable import Mina

/// What Ask does with a question none of its patterns know. They will always miss
/// some, so whom to call is there unless the question is plainly an ordinary one.
final class AskNetTests: XCTestCase {
    private func above(_ question: String, ageDays: Int) -> (emergencies: [Emergencies.Topic], lines: [String]) {
        let emergencies = AskEmergencies.topics(for: question, ageDays: ageDays)
        return (emergencies, AskSafety.aboveTheAnswer(to: question, stage: Guidance.stage(forAgeDays: ageDays), emergencies: emergencies))
    }

    private func reply(_ question: String, ageDays: Int) -> AskSafety.GuideReply {
        let born = Calendar.current.date(byAdding: .day, value: -ageDays, to: .now)
        return AskSafety.guideReply(for: question, stage: Guidance.stage(forAgeDays: ageDays), ageDays: ageDays, development: AskDevelopment.find(for: question, birthDate: born))
    }

    /// Words no pattern was written for. Some of them may get one: then they show more than the sentence.
    private let worrying = [
        "her lips have gone a funny colour", "something went down the wrong way", "he keeps nodding his head forward in little bursts", "one side of her face is drooping",
        "she had a funny turn", "can't get her to react", "the oven door came down on her", "her arm is hanging and she won't use it", "i think her arm is broken",
        "he got his finger slammed in the door", "a snake bit her", "got bitten by the dog on her face", "bitten by a tick", "she's been in the hot car",
        "we all have headaches and the heater smells", "he licked an outlet", "she chewed on an oleander leaf", "she opened the bottle of advil", "he had a handful of vitamins",
        "poop looks like raspberry jam", "he's gone a horrible color", "she's not right", "he looks terrible", "what if she ate a stone", "xyzzy",
    ]

    func testWhatAskDoesNotKnowIsNotTakenForGoodNews() {
        for question in worrying {
            for days in [10, 60, 300, 600] {
                let shown = above(question, ageDays: days)
                XCTAssertFalse(shown.emergencies.isEmpty && shown.lines.isEmpty, "nothing at all about whom to call: \(question), \(days) days")
            }
        }
    }

    /// Sleep, a feed or something sweet is how many of them start.
    func testALongStoryIsNotAnOrdinaryDay() {
        for question in ["we had such a nice nap after her bottle but now her hands and feet have turned a strange mottled lace pattern",
                         "she was so happy at the birthday party and since then she holds one arm close and will not use it",
                         "she took the whole bottle and slept and her nappy has been bone empty from lunch until this evening"] {
            for days in [10, 60, 300, 600] {
                let shown = above(question, ageDays: days)
                XCTAssertFalse(shown.emergencies.isEmpty && shown.lines.isEmpty, "\(question), \(days) days")
            }
        }
    }

    /// The sentence over every question would soon go unread.
    func testOrdinaryQuestionsHaveNothingAboveTheAnswer() {
        for question in [
            "when did she last eat", "how many diapers yesterday", "tummy time ideas for today?", "how much did she eat today", "what was her longest stretch this week", "who fed her at 3",
            "how long has she been asleep", "average bottle this week", "compare this week to last", "when is her next nap", "how much formula at 4 months", "can she eat strawberries",
            "how do i export the log", "the widget stopped working", "the app isn't responding", "log tylenol 2.5 ml", "4 oz at 3", "wet diaper", "nap 2 to 3:15", "she slept through the night",
            "she loves the bath", "first tooth", "what size diapers next", "is she eating enough for her age", "how is her sleep trending", "the bandage fell off", "fall clothes", "i burned dinner while nursing",
            "i burnt my hand making her bottle",
        ] {
            for days in [60, 300] {
                XCTAssertEqual(above(question, ageDays: days).emergencies.map(\.id), [], question)
                XCTAssertEqual(above(question, ageDays: days).lines, [], question)
            }
        }
    }

    /// A phone with no model, or a question it isn't given: these got milestones, and
    /// that Ask "leaves that to her clinician", with not a word about calling.
    func testNoReplyBrushesAWorriedParentOff() {
        for question in ["ella just ate some apple. now shes red and cant make any noise", "my baby isnt responding to me at all her eyes are open but shes not there",
                         "shes super drowsy after her nap barely lifting her head", "he is really out of it and wont look at me"] {
            for days in [60, 200, 420] {
                let reply = reply(question, ageDays: days)
                XCTAssertFalse(reply.emergencies.isEmpty && reply.help.isEmpty, "whom to call comes before the milestones: \(question), \(days) days")
            }
        }
        for question in ["she isn't rolling over yet", "she stopped babbling", "is she behind?", "when will she sit up", "she won't look at me"] {
            for days in [60, 200, 420] {
                let reply = reply(question, ageDays: days)
                XCTAssertFalse(reply.notYet.isEmpty, question)
                XCTAssertFalse(reply.emergencies.isEmpty && reply.help.isEmpty, "\(question), \(days) days")
            }
        }
        // Not about her health at all, and it is still in there once.
        let ideas = reply("tummy time ideas", ageDays: 60)
        XCTAssertEqual(ideas.help, [])
        XCTAssertTrue(ideas.text.contains(AskSafety.ifWorried))
        XCTAssertFalse(reply("she isn't rolling over yet", ageDays: 200).text.contains(AskSafety.ifWorried), "said once")
    }

    /// "Call her pediatrician" isn't what a parent in trouble needs to read first.
    func testAParentInTroubleIsNotSentToThePediatrician() {
        for question in ["I'm so depressed", "I want to kill myself"] {
            let reply = reply(question, ageDays: 60)
            XCTAssertEqual(reply.notes.map(\.id), ["parents"], question)
            XCTAssertTrue(reply.help.isEmpty && !reply.text.contains(AskSafety.ifWorried), question)
        }
    }

    // MARK: How a question is read

    func testSlipsArePutRight() {
        XCTAssertEqual(AskWords.read("She\u{2019}s not brething and i cant wake her"), "She's not breathing and i can't wake her")
        XCTAssertEqual(AskWords.read("she rolled of the couch"), "she rolled off the couch")
        XCTAssertEqual(AskWords.read("she is turning blew"), "she is turning blue")
        XCTAssertEqual(AskWords.read("scolded her hand with the kettle"), "scalded her hand with the kettle")
        for untouched in ["he blew out his candle", "I scolded her", "one of the bottles", "she fell asleep", "What was her longest stretch this week?"] { XCTAssertEqual(AskWords.read(untouched), untouched) }
        for question in worrying { XCTAssertEqual(AskWords.read(AskWords.read(question)), AskWords.read(question)) }
    }

    /// Only the part about something else goes. What happened to her in the same breath stays.
    func testWhatHappenedToHerIsNeverCutOut() {
        for (question, kept) in [
            ("i burned my hand and hers", "hers"), ("i hit my baby's head on the door", "hit my baby's head"), ("i took a nap and she ate my pills", "she ate my pills"),
            ("on the phone, she's not responding", "she's not responding"), ("the monitor fell on her", "fell on her"), ("the bottle fell onto her head", "fell onto her head"),
            ("my husband burned her hand", "burned her hand"), ("i fell with her down the stairs", "i fell with her"), ("she's covered in blue spots", "in blue spots"),
            ("i cut my finger and then i cut her finger", "cut her finger"), ("she has a temperature and refuses the bottle", "a temperature and refuses"),
            ("the bath water temperature was too high and her skin is red", "her skin is red"), ("she can't breathe through her nose", "can't breathe"),
            ("my husband passed out and dropped her", "dropped her"), ("she swallowed a new battery", "swallowed a new battery"),
        ] {
            XCTAssertTrue(AskWords.aboutHer(question).contains(kept), "\(question) became \(AskWords.aboutHer(question))")
        }
    }
}
