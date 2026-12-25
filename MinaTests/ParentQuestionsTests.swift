import XCTest
@testable import Mina

/// The answers behind "Questions parents ask": found by the words a parent would use, only at the ages
/// they are for, and never in the way of whom to call.
final class ParentQuestionsTests: XCTestCase {
    private let calendar = Calendar.current
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func born(_ months: Int) -> Date { calendar.date(byAdding: .day, value: -3, to: calendar.date(byAdding: .month, value: -months, to: now)!)! }
    private func ask(_ question: String, _ months: Int, isEmergency: Bool = false, in region: HelpRegion = .unitedStates) -> [AskQuestions.Answer] {
        AskQuestions.answers(for: question, birthDate: born(months), isEmergency: isEmergency, on: now, in: region)
    }
    private func ids(_ question: String, _ months: Int) -> [String] {
        ask(question, months).compactMap { answer in ParentQuestions.all.first { $0.title == answer.title }?.id }
    }

    /// Three plain ways of asking each, the last with a typing error in it, and an age for it.
    private let ways: [(id: String, months: Int, asked: [String])] = [
        ("too-much", 1, ["I can't take the crying any more", "is it ok to walk away when she won't stop crying", "i cant take her cryign anymore"]),
        ("calming", 1, ["how do I calm a fussy baby", "why does she cry so much every evening", "she wont stop cryng what can I do"]),
        ("sun-heat-water", 3, ["can she wear sunscreen", "how do I keep her cool in the heat", "when can i use suncreen on her"]),
        ("after-shots", 4, ["is a fever after her shots normal", "her leg is sore after the vaccine", "is it normal that shes sleepy after her vacines"]),
        ("cold", 8, ["what can I do for her stuffy nose", "can I give her cough medicine", "she has a cold and a coff"]),
        ("constipation", 5, ["is she constipated", "she hasn't pooped in four days", "how do i help a constapated baby"]),
        ("diaper-rash", 5, ["how do I treat diaper rash", "her bottom is red and raw", "what cream for a dipaer rash"]),
        ("cradle-cap", 2, ["how do I get rid of cradle cap", "she has yellow crusty flakes on her scalp", "what is craddle cap"]),
        ("teething", 7, ["how can I help her with teething", "are amber necklaces safe", "what helps with teathing pain"]),
        ("tantrums", 20, ["how do I handle tantrums", "she hits other kids", "how do i stop her bitting"]),
        ("picky-eating", 24, ["she won't eat vegetables", "how do I deal with a picky eater", "she wont eat any vegtables"]),
        ("potty", 26, ["when should I start potty training", "she started having accidents again", "how do i start poty traning"]),
        ("diarrhea", 14, ["what do I do about diarrhea", "she has diarrhea, what can she eat", "what helps with diarhea"]),
        ("temperature", 2, ["how do I take her temperature", "should I use a rectal thermometer", "how do i check her temprature"]),
        ("pacifier", 1, ["is a pacifier ok", "is it bad that she sucks her thumb", "when can she have a pacifer"]),
        ("eyes", 1, ["her eye is goopy", "why is her eye red", "she has yellow discharge from her eye and its swolen"]),
        ("thrush", 2, ["does she have thrush", "what are the white patches in her mouth", "she has white pathces on her tongue"]),
        ("flat-head", 3, ["her head is flat on one side", "is her soft spot normal", "how do i fix a flat heda"]),
        ("separation", 10, ["she cries when I leave", "how do I help with separation anxiety", "how long does seperation anxiety last"]),
        ("visitors", 0, ["can people visit her in the first weeks", "should visitors wear a mask", "do visiters need a flu shot"]),
        ("night-terrors", 26, ["she screams in the middle of the night but she's still asleep", "she wakes up screaming and doesn't know who I am", "does she have night terrers"]),
        ("toothbrushing", 20, ["she won't let me brush her teeth", "she screams bloody murder when we brush her teeth", "how do i get her to brush her teath"]),
        ("daycare-cold", 20, ["can she go to daycare with a runny nose", "should I send her to daycare if she has a cough", "can she go to daycre with a cold"]),
        ("drinks", 18, ["how much juice can she have", "how much water should she drink", "is apple jucie ok"]),
    ]

    func testEachIsFoundByThreePlainWaysOfAsking() {
        XCTAssertEqual(ways.map(\.id), ParentQuestions.all.map(\.id))
        for way in ways {
            XCTAssertEqual(way.asked.count, 3)
            for asked in way.asked { XCTAssertEqual(ids(asked, way.months).first, way.id, asked) }
        }
    }

    /// Whoever types a title off the screen gets that answer.
    func testEachIsFoundByItsTitle() {
        for question in ParentQuestions.all { XCTAssertTrue(ids(question.title, question.months.lowerBound).contains(question.id), question.title) }
    }

    func testNoneIsThereAtAnAgeItIsNotFor() {
        for months in 0..<90 {
            let shown = ParentQuestions.at(months: months).map(\.id)
            XCTAssertEqual(shown.isEmpty, months >= 72, "\(months) months")
            for way in ways {
                let question = ParentQuestions.all.first { $0.id == way.id }!, isFor = question.months.contains(months)
                XCTAssertEqual(shown.contains(way.id), isFor, "\(way.id) at \(months) months")
                for asked in way.asked { XCTAssertEqual(ids(asked, months).contains(way.id), isFor, "\(asked), at \(months) months") }
            }
        }
        XCTAssertEqual(AskQuestions.answers(for: "how do I handle tantrums", birthDate: nil, on: now, in: .unitedStates), [], "without a birthday she may be a newborn")
    }

    /// Two to five lines at every age, the last one with whom to call.
    func testEachIsShortAndSaysWhenToCall() {
        for question in ParentQuestions.all {
            for months in question.months {
                let lines = question.lines(months: months, in: .unitedStates), place = "\(question.id) at \(months) months"
                XCTAssertTrue((2...5).contains(lines.count), "\(place): \(lines.count) lines")
                XCTAssertTrue(lines.last?.contains("pediatrician") ?? false || lines.last?.contains("911") ?? false, place)
                XCTAssertEqual(Set(lines).count, lines.count, place)
                for line in lines { XCTAssertLessThan(line.count, 260, line) }
                XCTAssertFalse(question.lines(months: months, in: .elsewhere).contains { $0.contains("911") }, place)
            }
            XCTAssertTrue(question.written.allSatisfy { !$0.months.clamped(to: question.months).isEmpty }, "a line of \(question.id) is never shown")
            XCTAssertFalse(question.sources.isEmpty)
            XCTAssertTrue(question.sources.allSatisfy { $0.url.hasPrefix("https://www.healthychildren.org/") || $0.url.hasPrefix("https://www.cdc.gov/") || $0.url.hasPrefix("https://pmc.ncbi.nlm.nih.gov/") || $0.url.hasPrefix("https://safetosleep.nichd.nih.gov/") || $0.url.hasPrefix("https://www.aap.org/") })
        }
    }

    /// What a parent does who can't take any more is on top at every age.
    func testTheScreenIsInOrder() {
        for months in 0..<72 { XCTAssertEqual(ParentQuestions.at(months: months).first?.id, "too-much") }
        XCTAssertEqual(ParentQuestions.at(months: 1).map(\.id), ["too-much", "calming", "visitors", "cradle-cap", "flat-head", "diaper-rash", "pacifier", "daycare-cold", "sun-heat-water", "after-shots", "cold", "constipation", "diarrhea", "temperature", "eyes", "thrush"])
        XCTAssertEqual(ParentQuestions.at(months: 20).map(\.id), ["too-much", "teething", "diaper-rash", "tantrums", "potty", "separation", "picky-eating", "night-terrors", "pacifier", "toothbrushing", "drinks", "daycare-cold", "sun-heat-water", "after-shots", "cold", "constipation", "diarrhea", "temperature", "eyes", "thrush"])
        XCTAssertEqual(ParentQuestions.detail(months: 1), "Crying, visitors, cradle cap and more")
        XCTAssertEqual(ParentQuestions.detail(months: 20), "Teething, diaper rash, tantrums and more")
    }

    // MARK: Beside whom to call

    private func reply(_ question: String, _ months: Int, with answers: [AskQuestions.Answer]) -> AskSafety.GuideReply {
        AskSafety.guideReply(for: question, stage: Guidance.stage(birthDate: born(months), on: now), ageDays: ChildAge.days(birthDate: born(months), on: now), answers: answers, in: .unitedStates)
    }

    /// Whom to call and the Guide's "When to get help" are the same with an answer under them, and an emergency has its card.
    func testAnAnswerTakesNothingFromWhomToCall() {
        let emergencies = ["she stopped breathing after her shots", "she fell off the changing table and won't stop crying", "she swallowed a button battery, she was teething on it", "she had a seizure with her cold",
                           "she turned blue from coughing", "I left her in a hot car and she's unresponsive", "she drank the diaper cream", "she was choking on a teething necklace"]
        for question in emergencies + ways.flatMap(\.asked) {
            for months in [1, 5, 9, 20, 30] {
                let isEmergency = !AskEmergencies.topics(for: question, ageDays: ChildAge.days(birthDate: born(months), on: now), in: .unitedStates).isEmpty
                let answers = ask(question, months, isEmergency: isEmergency), with = reply(question, months, with: answers), without = reply(question, months, with: [])
                XCTAssertEqual(with.emergencies.map(\.id), without.emergencies.map(\.id), question)
                XCTAssertEqual(with.help, without.help, question)
                XCTAssertTrue(with.text.contains(AskSafety.whoToCall(with.emergencies, in: .unitedStates)), "\(question): \(with.text)")
                if emergencies.contains(question) { XCTAssertFalse(with.emergencies.isEmpty && with.help.isEmpty, question) }
                if !answers.isEmpty { XCTAssertFalse(with.text.contains("Nothing on the Guide's list matched"), "\(question): an answer, and then that there is none") }
            }
        }
    }

    /// With a sign that something is wrong there was the Guide's whole list. It is still there, under the answer.
    func testWithSignsTheWholeListStays() {
        for question in ["she has a cough and is so weak", "she's teething and acting really weird", "she is constipated and looks pale"] {
            let answers = ask(question, 8)
            XCTAssertFalse(answers.isEmpty, question)
            XCTAssertEqual(reply(question, 8, with: answers).list, HelpRegion.unitedStates.whenToGetHelp(Guidance.stage(birthDate: born(8), on: now)), question)
        }
        XCTAssertEqual(reply("can I give her cough medicine", 8, with: ask("can I give her cough medicine", 8)).list, [])
    }

    /// She is telling of one, so what to do about sunscreen can wait. A parent who can't take any more is told what to do in any case.
    func testOnlyWhatWasAskedIsShownInAnEmergency() {
        XCTAssertEqual(ask("she stopped breathing after her shots", 4, isEmergency: true), [])
        XCTAssertEqual(ask("is a seizure after her shots normal", 4, isEmergency: true).count, 1)
        XCTAssertEqual(ask("I shook her", 2, isEmergency: true).first?.title, ParentQuestions.tooMuch.title)
    }

    /// What to do with a parent who says so: whom to call for her, and for them.
    func testShakenOrAboutToBe() {
        for question in ["I shook her", "my husband shook her because she wouldn't stop", "the nanny has shaken the baby", "she was shaken by the babysitter", "somebody shook my baby really hard"] {
            XCTAssertEqual(AskEmergencies.topics(for: question, ageDays: 60, in: .unitedStates).map(\.id), ["head"], question)
            XCTAssertEqual(ids(question, 2).first, "too-much", question)
        }
        for question in ["she shook her head", "she shook her rattle", "I shook her bottle", "she shook her hips to the music", "is it dangerous to shake a baby"] {
            XCTAssertEqual(AskEmergencies.topics(for: question, ageDays: 400, in: .unitedStates).map(\.id), [], question)
        }
        XCTAssertFalse(AskEmergencies.topics(for: "he has been asleep for 9 hours and I shook him and nothing", ageDays: 60, in: .unitedStates).contains { $0.id == "head" }, "to wake him")
        for question in ["I can't take her crying any more", "i cant take it anymore", "I'm so angry at her", "I'm afraid I'll hurt her", "I'm losing my patience with her", "I feel sad all the time since she was born", "I'm so overwhelmed", "I cry all the time"] {
            XCTAssertEqual(AskDevelopment.find(for: question, birthDate: born(2), on: now, in: .unitedStates)?.notes.map(\.id), ["parents"], question)
        }
        for question in ["I can't take her crying any more", "i cant take it anymore", "I can't take this screaming"] {
            XCTAssertFalse(AskSafety.help(for: question, stage: Guidance.stage(birthDate: born(2), on: now), in: .unitedStates).contains { $0.hasPrefix("Won't wake") }, "\(question): it's the parent who can't take it")
        }
        for question in ["she won't take the bottle", "she won't take it any more", "she has trouble feeding", "I can't wake her", "she can't take her bottle"] {
            XCTAssertTrue(AskSafety.help(for: question, stage: Guidance.stage(birthDate: born(2), on: now), in: .unitedStates).contains { $0.hasPrefix("Won't wake") }, question)
        }
    }

    /// "She won't eat vegetables" had 911 and dehydration above it, and a stuffy nose the line on blankets.
    func testAnOrdinaryQuestionHasNoAlarmAboveIt() {
        func help(_ question: String, _ months: Int) -> [String] { AskSafety.help(for: question, stage: Guidance.stage(birthDate: born(months), on: now), in: .unitedStates) }
        for question in ["she won't eat vegetables", "she doesn't eat any fruit", "she won't eat her veggies"] { XCTAssertEqual(help(question, 24), [], question) }
        for question in ["she won't eat", "she won't eat anything", "she won't eat vegetables or drink milk", "she won't eat fruit and hasn't peed", "she isn't eating or drinking", "she has diarrhea"] { XCTAssertNotEqual(help(question, 24), [], question) }
        XCTAssertEqual(AskSleep.lines(for: "what can I do for her stuffy nose at night", birthDate: born(2), on: now), [])
        XCTAssertEqual(AskSleep.lines(for: "can she sleep with her stuffy", birthDate: born(2), on: now).isEmpty, false)
        XCTAssertEqual(AskSleep.lines(for: "she only sleeps when I hold her", birthDate: born(1), on: now), [Guidance.herOwnBed, Guidance.neverOnASofa])
        XCTAssertTrue(AskEmergencies.topics(for: "she ate some diaper cream", ageDays: 300, in: .unitedStates).contains { $0.id == "poison" })
        XCTAssertEqual(AskEmergencies.topics(for: "which diaper cream should I use", ageDays: 300, in: .unitedStates).map(\.id), [])
    }

    // MARK: What isn't about it

    func testOtherQuestionsStayWithTheLog() {
        let others: [(String, Int)] = [
            ("how much did she eat today", 2), ("how many times did she spit up", 2), ("when were her last shots", 5), ("when are her next shots", 5), ("how long was her longest stretch this week", 2),
            ("how is her sleep trending", 3), ("I can't take the medicine while nursing", 2), ("she's shaking her rattle", 5), ("she is shaking her head", 10),
            ("is the cold bottle ok for her", 3), ("her hands are cold", 1), ("is she cold at night", 2), ("she hit her head", 20), ("did she hit her milk goal", 20), ("she hits every milestone", 20), ("cut her nails", 14),
            ("how do I log a cold bath", 4), ("I have a cold, can I breastfeed", 2), ("can I leave a water bottle in the car", 5), ("he hit 32 ounces today", 14), ("what milestones has she hit so far", 14), ("how much did Mina cough last night", 8), ("when does she need her next bath", 4), ("which car seat is best", 8), ("she loves her bath", 8), ("how much does she weigh", 8), ("the nose of her toy", 5),
            ("how often should she poop", 90), ("she had 4 oz at 3", 2), ("is she eating enough for her age", 2), ("when is her next feed", 2), ("she wants to be held", 2), ("does she need vitamin D", 2),
            ("she fell asleep in the car", 4), ("is the room too hot for her to sleep", 4), ("she only wakes at night", 16), ("she pooped twice today", 5), ("she took a few bites of banana", 14),
        ]
        for (question, months) in others { XCTAssertEqual(ids(question, months), [], question) }
        XCTAssertEqual(ids("I can't take her temperature", 2), ["temperature"], "not a parent who can't take any more")
    }
}
