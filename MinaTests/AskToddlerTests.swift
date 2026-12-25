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

    // MARK: A picky evening

    /// Had when to call about a fever and whom to call when she can't be woken, for "won't eat" and "barely ate".
    func testPickyIsNotIll() {
        for question in ["she won't eat anything but pasta", "she won't eat anything except bananas", "she won't eat what i make", "she refuses to eat anything i cook", "all she eats is crackers and cheese",
                         "she barely ate dinner again", "she hardly touched her lunch or dinner today", "she didn't eat her dinner", "she won't eat anything but pasta no matter what i try, is that normal"] {
            let shown = ask(question, 20)
            XCTAssertEqual(shown.help, [], question)
            XCTAssertEqual(shown.answers, [picky], "\(question): its last line says when to call")
        }
    }

    func testNotEatingIsStillASign() {
        for question in ["she won't eat anything", "she barely ate today", "she hasn't eaten all day", "she won't eat or drink anything", "she won't eat anything but she has a fever", "she won't eat anything but the fever is gone",
                         "she barely ate dinner and she's so sleepy", "she barely ate dinner and won't drink", "she barely ate dinner and threw up", "she won't eat anything but pasta and has no wet diapers",
                         "she didn't eat her dinner and she's burning up", "she refuses to eat", "she refuses to drink", "she barely ate dinner three days in a row", "she won't eat anything but yogurt and her throat hurts",
                         "she won't eat anything but pasta and she's losing weight", "she hasn't eaten breakfast lunch or dinner", "she barely ate breakfast and is acting weird",
                         "she barely ate dinner and has a cough"] {
            XCTAssertNotEqual(ask(question, 20).help, [], question)
        }
        for question in ["she hasn't eaten dinner for three days and is losing weight", "she barely ate breakfast and is acting weird"] { XCTAssertEqual(ask(question, 20).answers, [], "\(question): not that being picky is normal") }
        for question in ["she won't eat anything but bananas", "she barely ate dinner again"] { XCTAssertNotEqual(ask(question, 8).help, [], "\(question): under a year that answer isn't there") }
    }

    /// "Refuses her nap" had the line on a child who can't be woken.
    func testWhatElseSheRefuses() {
        for question in ["she refuses her nap now", "she refuses to nap", "she refuses to go to bed", "she refuses to share", "she refuses to get dressed", "she refuses to sit on the potty", "she refuses to poop on the potty"] { XCTAssertEqual(ask(question, 32).help, [], question) }
        for question in ["she refuses her nap and her milk", "she refuses to walk", "she refuses everything", "she refuses her bottle", "she refuses to nap and she has a fever", "she refuses to nap or drink"] { XCTAssertNotEqual(ask(question, 32).help, [], question) }
    }

    // MARK: Screams, tantrums and teeth

    /// Had the emergency department, for "scream".
    func testAScreamWithAReason() {
        for question in ["she screams when i leave her at daycare", "she screams every time i drop her off at daycare", "she screams when i say no", "she screams because i turned off the tv", "screaming fit in the grocery store again what should i have done"] {
            XCTAssertEqual(ask(question, 28).help, [], question)
        }
        for question in ["she screams when i say no", "she screams because i turned off the tv", "screaming fit in the grocery store again what should i have done", "she has a screaming fit every night at bath time"] { XCTAssertEqual(ask(question, 28).answers, [tantrums], question) }
        XCTAssertFalse(ask("she screams bloody murder when we brush her teeth", 31).help.contains { $0.contains("vomiting blood") }, "no blood")
        XCTAssertTrue(ask("she threw up and it was bloody", 31).help.contains { $0.contains("vomiting blood") })
        for question in ["she has been screaming for an hour", "she won't stop screaming", "she screams when i pick her up", "she screams when i leave her and nothing calms her", "she's been screaming since daycare", "she screams when i touch her belly",
                         "she screams when i put her down", "she screams when i say no and she has a stiff neck"] {
            XCTAssertNotEqual(ask(question, 28).help, [], question)
        }
    }

    /// The card on a hit to the head stays, for she may have hurt herself. Under it, what to do about the habit.
    func testBangingHerHeadInATantrum() {
        for question in ["she bangs her head on the floor when she's mad", "she hits her head against the wall when she's upset", "he keeps banging his head on the crib whenever he gets angry", "she smacks her forehead with her hand when frustrated"] {
            let shown = ask(question, 18)
            XCTAssertEqual(shown.cards, ["head"], question)
            XCTAssertEqual(shown.answers, [tantrums], question)
        }
        for question in ["she banged her head on the floor", "she was mad and fell off the couch", "she bangs her head on the floor when she's mad and now she's throwing up"] { XCTAssertEqual(ask(question, 18).answers, [], question) }
    }

    func testWhomSheBit() {
        for question in ["she bit another kid at daycare today", "she bit her brother", "she bit me", "he bit a boy in his class", "another biting report from preschool", "threw herself on the floor at the store"] { XCTAssertEqual(ask(question, 24).answers, [tantrums], question) }
        for question in ["she bit her tongue", "she bit me while nursing", "a dog bit her on the face", "she bites the toothbrush and cries", "she bites her crib", "she threw herself off the couch"] { XCTAssertFalse(ask(question, 24).answers.contains(tantrums), question) }
    }

    // MARK: Not about how she learns

    /// Climbing out of her crib had "Practice moves together: kicking, jumping", and a night terror what she should know by two.
    func testNotAMilestone() {
        for question in ["she climbed out of her crib tonight", "she can climb out of her crib now", "she keeps climbing over the baby gate", "she always walks on her toes", "tiptoe walking all the time",
                         "she wakes up screaming and doesn't know who i am", "she started stuttering this week", "she gets stuck on words and repeats the first sound"] {
            XCTAssertNil(ask(question, 26).development, question)
        }
        XCTAssertNotEqual(ask("she wakes up screaming and doesn't know who i am", 26).help, [], "that stays")
        for question in ["she climbs on everything", "she isn't climbing yet", "she doesn't know who i am", "how can i help her talk"] { XCTAssertNotNil(ask(question, 26).development, question) }
    }

    /// Had "Follow her lead", for "toys".
    func testSharing() {
        for question in ["she won't share her toys", "she grabs toys from other kids", "she fights over toys with her cousin", "how do i teach her to share"] {
            let found = ask(question, 24).development
            XCTAssertEqual(found?.notes.map(\.id) ?? [], [], question)
            XCTAssertEqual(found?.ideas ?? [], ["Give her time with other children, even if they only play side by side."], question)
        }
    }

    /// "How much should she run around" was answered as if she couldn't run.
    func testHowMuchSheShouldMove() {
        for question in ["how much should she run around every day", "does she need to play outside every day", "how much exercise does she need", "how long should she be active every day"] {
            let found = ask(question, 24).development
            XCTAssertEqual(found?.notYet, false, question)
            XCTAssertEqual(found?.notes.first?.id, "movement", "\(question): it has the three hours")
        }
        for question in ["how much water should she drink outside", "how long was she active today"] { XCTAssertNil(ask(question, 24).development, question) }
        XCTAssertEqual(ask("should she be running by now", 24).development?.notYet, true)
    }

    func testWhatSheShouldSay() {
        for (question, months, line) in [("how many words is normal for 21 months", 21, "combines at least two words"), ("nobody can understand what she says", 33, "talks well enough for others to understand")] {
            let found = ask(question, months).development
            XCTAssertEqual(found?.notYet, true, question)
            XCTAssertTrue(found?.milestones.contains { $0.contains(line) } ?? false, "\(question): \(found?.milestones ?? [])")
        }
        for question in ["i can't understand why she's so fussy", "i can't understand her cough"] { XCTAssertNil(ask(question, 33).development, question) }
    }

    func testARainyDay() {
        for question in ["what can we do inside on a rainy day", "she's bored", "how do i keep her busy indoors", "fun stuff for the weekend with a two year old"] { XCTAssertGreaterThan(ask(question, 26).development?.ideas.count ?? 0, 3, question) }
        XCTAssertNil(ask("she wakes at 4:30 ready to play", 26).development, "that is about her sleep")
    }

    func testMoreOfAPickyEvening() {
        for question in ["she skipped dinner completely but fine otherwise", "she lives on goldfish and air", "she threw her whole dinner on the floor"] { XCTAssertEqual(ask(question, 24).answers, [picky], question) }
    }

    // MARK: What the Guide says at her age

    func testItFindsTheLine() {
        for (question, months, start) in [
            ("what shots does she get next", 18, "18-month vaccines: "), ("is she due for any shots", 24, "18-month vaccines: "), ("which vaccines are next", 13, "15-month vaccines: "),
            ("does she still need vitamin d", 20, "Vitamin D: 600 IU"), ("should she take a multivitamin", 30, "Vitamin D: 600 IU"),
            ("can we switch to low fat milk now", 24, "From 2 on, low-fat"), ("whole milk or 2% at this age", 32, "From 2 on, low-fat"), ("can we switch to low fat milk now", 20, "Whole milk until she's 2"),
            ("how do i switch from formula to cow's milk", 13, "Whole cow's milk"), ("when do i take the bottle away", 15, "Be done with bottles"), ("how many cups of milk a day", 22, "Whole milk until she's 2"), ("how much milk should she drink a day", 33, "From 2 on, low-fat"), ("she still wants a bottle at bedtime", 17, "Be done with bottles"),
            ("can she have honey now", 14, "No honey or honey products before 12 months"), ("can she have peanut butter now", 13, "Until she is 4 or older"), ("how many hours should she be sleeping", 19, "11–14 hours"),
        ] {
            let shown = ask(question, months)
            XCTAssertTrue(shown.atHerAge.contains { $0.hasPrefix(start) }, "\(question), \(months) months: \(shown.atHerAge)")
            XCTAssertNil(shown.development, question)
        }
        XCTAssertFalse(ask("what shots does she get next", 18).atHerAge.contains { $0.contains("screening") }, "a screening is no shot")
        XCTAssertEqual(ask("she cries when she gets her shots", 15).atHerAge, [])
        XCTAssertFalse(ask("can we switch to low fat milk now", 32).atHerAge.contains { $0.contains("Whole") }, "that was before she was two")
    }

    /// The model had her sleep, her meals and what to watch for, and nothing of her teeth, her car seat or her shots.
    func testTheModelGetsThemToo() {
        let now = Date.now, birth = Calendar.current.date(byAdding: .month, value: -20, to: now)!, stage = Guidance.stage(birthDate: birth, on: now)
        func data(_ question: String) -> String {
            AskContext.build(babyName: "Ada", birthDate: birth, entries: [], unit: .ounces, now: now, atHerAge: AskAtHerAge.lines(for: question, stage: stage, in: .unitedStates), in: .unitedStates)
        }
        let plain = data("how did she sleep last night")
        for (question, start) in [("how much toothpaste should i use", "Brush her teeth twice a day"), ("can i turn her car seat around", "In the car, she rides facing the rear"),
                                  ("what shots does she get next", "18-month vaccines: "), ("does she still need vitamin d", "Vitamin D: 600 IU")] {
            XCTAssertFalse(plain.contains(start), start)
            XCTAssertTrue(data(question).contains("\n" + start), question)
        }
        let sleep = data("how many hours should she be sleeping")
        XCTAssertEqual(sleep, plain, "it has that line already")
    }
}
