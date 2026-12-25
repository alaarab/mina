import XCTest
@testable import Mina

/// Without the model, Ask said "Nothing on the Guide's list matched" to questions the Guide answers a tab away.
final class AskAtHerAgeTests: XCTestCase {
    private func stage(_ days: Int) -> GuideStage { Guidance.stages.first { $0.ageDays.contains(days) }! }
    private func lines(_ question: String, _ days: Int, isEmergency: Bool = false) -> [String] { AskAtHerAge.lines(for: question, stage: stage(days), isEmergency: isEmergency, in: .unitedStates) }

    /// The question, her age in days, and the start of a line that has to be there.
    private let asked: [(String, Int, String)] = [
        ("is she getting enough milk", 20, "7–10 feeds a day"), ("is she getting enough milk", 20, "6+ wet a day"), ("how much formula does she need", 40, "6–8 feeds a day"), ("how often should she eat", 5, "8–12 feeds a day"),
        ("how much milk should she drink", 400, "Whole cow's milk"), ("why does she want to nurse every hour in the evening", 20, "Cluster feeding"), ("is she having a growth spurt", 20, "Growth spurts at 2–3 weeks"),
        ("is it normal that she spits up after every feed", 20, "Burp her midway"), ("is it normal that she spits up after every feed", 20, "Worth a call: spit-up is normal"), ("how should I burp her", 20, "Burp her midway"),
        ("she gets hiccups all the time", 20, "Burp her midway"), ("does she need vitamin D drops", 40, "Vitamin D: 400 IU"), ("does she need vitamins", 400, "Vitamin D: 600 IU"),
        ("when can she start solid foods", 120, "Start at about 6 months"), ("is baby led weaning safe", 190, "Soft or pureed food"), ("when should she stop using a bottle", 300, "Be done with bottles"),
        ("how often should she poop", 10, "6+ wet and 3–4+ dirty"), ("what color should her poop be", 4, "Stools turn mustard-yellow"), ("is green poop normal", 2, "By day 3–4 stools turn green"),
        ("how do I clean her umbilical cord", 5, "Sponge baths until the cord stump"), ("when does the cord fall off", 5, "The cord stump usually falls off"), ("is the cord supposed to smell", 9, "Worth a call: redness, swelling or a smell"),
        ("what are the bumps on her face", 20, "Peeling skin, baby acne"), ("how often should I bathe her", 40, "Sponge baths"), ("how many layers should she wear", 40, "One layer more"),
        ("when will she sleep through the night", 80, "14–16 hours"), ("why is her sleep getting worse again", 120, "Phases of more night waking"), ("why does she wake up every two hours", 40, "14–17 hours"), ("how many naps does she need", 80, "Naps consolidate slowly"),
        ("she has her days and nights mixed up", 10, "Day/night confusion usually"), ("she only sleeps when I hold her", 20, "You can't spoil a newborn"),
        ("when do I start brushing her teeth", 200, "Brush her teeth twice a day"), ("when should she see a dentist", 100, "First dentist visit"), ("when can she face forward in the car", 400, "In the car, she rides facing the rear"),
        ("is she gaining enough", 20, "Gaining 5–7 oz a week"), ("which shots does she get next", 40, "2-month visit"), ("does she need iron", 300, "Ask when her iron is checked"),
    ]

    func testItFindsWhatTheGuideSays() {
        for (question, days, start) in asked {
            let found = lines(question, days)
            XCTAssertTrue(found.contains { $0.hasPrefix(start) }, "\(question), at \(days) days: \(found)")
            XCTAssertLessThanOrEqual(found.count, 4, question)
            let reply = AskSafety.guideReply(for: question, stage: stage(days), answers: [AskQuestions.Answer(title: AskAtHerAge.title, lines: found)], in: .unitedStates)
            XCTAssertFalse(reply.text.contains("Nothing on the Guide's list matched"), question)
        }
    }

    /// The Guide's list of colors to call about goes with it.
    func testWhichColorsToCallAbout() {
        for question in ["what color should her poop be", "is this poop color normal"] {
            XCTAssertTrue(lines(question, 60).contains { $0.hasPrefix("White, light gray, red, or black") }, question)
            XCTAssertTrue(lines(question, 400).contains { $0.hasPrefix("White or light gray") }, question)
        }
    }

    /// Word for word: each is a line of the Guide, or one of its reasons to call.
    func testNothingIsACopy() {
        var guide: [String] = Guidance.everyday
        for list in [Guidance.olderEveryday, Guidance.solids, Guidance.safeSleep] { guide += list }
        for stage in Guidance.stages {
            for list in [stage.feeding, stage.diapers, stage.sleep, stage.growth, stage.checkups] { guide += list }
            for line in stage.watchFor { guide.append(AskSafety.worthACall(line)) }
        }
        guide += HelpRegion.unitedStates.whenToGetHelp(stage(60))
        for (question, days, _) in asked {
            for line in lines(question, days) { XCTAssertTrue(guide.contains(line), line) }
        }
    }

    func testAnotherAgeHasItsOwnOrNone() {
        XCTAssertEqual(lines("how should I burp her", 400), [])
        XCTAssertEqual(lines("when can she start solid foods", 800), [])
        XCTAssertEqual(lines("what are the bumps on her face", 400), [], "newborn acne isn't what she has at one")
        XCTAssertEqual(lines("is this rash on her face normal", 20), [], "a rash may be something else")
        XCTAssertFalse(lines("how much milk should she drink", 400).contains { $0.contains("feeds a day") })
    }

    /// Pus at the cord: the line to call about comes before the one on baths.
    func testWhatToCallAboutComesFirst() {
        XCTAssertEqual(lines("there's pus coming from her belly button and it's red around it", 9).first, "Worth a call: redness, swelling or a smell around the cord stump.")
    }

    func testTheLogAndAnEmergencyAreNotForIt() {
        for question in ["how much did she eat today", "how many wet diapers has she had today", "when did she last poop", "how long did she sleep last night", "what is her average feed", "when were her last shots", "what's the weather", "how much did Mina eat", "how much milk is in the freezer", "she's spitting up green", "is she getting enough tummy time", "she doesn't like sitting in her car seat", "when is my postpartum checkup", "she fell"] {
            XCTAssertEqual(lines(question, 40), [], question)
        }
        XCTAssertEqual(lines("she fell off the bed and only sleeps when I hold her", 40, isEmergency: true), [])
        XCTAssertEqual(AskAtHerAge.lines(for: "how should I burp her", stage: nil, in: .unitedStates), [])
    }
}
