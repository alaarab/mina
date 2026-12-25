import XCTest
@testable import Mina

/// Ask has the Guide's lines on how long milk keeps, and on what to do if she drank old milk, and no answer of its own to that.
final class AskMilkTests: XCTestCase {
    private typealias Milk = MilkStorage
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 15, hour: 12))!
    private func born(_ months: Int) -> Date { Calendar.current.date(byAdding: .month, value: -months, to: now)! }
    private func asked(_ question: String, months: Int = 3) -> [String] { AskMilk.lines(for: question, birthDate: born(months), on: now) }

    private let anyBottle = [Milk.started, Milk.breastRoom, Milk.breastFridge, Milk.breastWarmed, Milk.breastThawed, Milk.formulaRoom, Milk.formulaFridge, Milk.bornEarly]
    private let breast = [Milk.started, Milk.breastRoom, Milk.breastFridge, Milk.breastWarmed, Milk.breastThawed, Milk.breastFreezer, Milk.bornEarly]
    private let breastFrozen = [Milk.started, Milk.breastRoom, Milk.breastFridge, Milk.breastWarmed, Milk.breastThawed, Milk.breastFreezer, Milk.freezeSoon, Milk.oldestFirst, Milk.bornEarly]
    private let formula = [Milk.started, Milk.formulaRoom, Milk.formulaFridge, Milk.formulaOpened, Milk.formulaPowder, Milk.formulaNever, Milk.bornEarly]
    private let mixedFormula = [Milk.started, Milk.formulaRoom, Milk.formulaFridge, Milk.bornEarly]

    func testAskHasTheLinesForWhatItIsAsked() {
        for (question, lines) in [
            ("is this bottle still good", anyBottle), ("Is this bottle still OK?", anyBottle), ("the bottle has been out for 2 hours, is it still good", anyBottle), ("how long can a bottle sit out", anyBottle),
            ("can I still use this bottle, it sat on the counter overnight", anyBottle), ("when should I throw out a bottle", anyBottle), ("can she drink a bottle that was left out", anyBottle), ("how long is a bottle good for", anyBottle),
            ("can i give her a bottle i made 3 hours ago", anyBottle), ("can i give her the bottle from earlier", anyBottle), ("bottle i made this morning is it safe", anyBottle), ("can i make bottles the night before", anyBottle), ("should i dump this bottle", anyBottle),
            ("how long can breast milk sit out", breast), ("how long does breast milk last in the fridge", breast), ("how long is pumped milk good at room temperature", breast), ("can I leave breast milk out overnight", breast),
            ("does breast milk go bad", breast), ("how do I store breast milk", breast), ("how many days does breastmilk keep", breast), ("breast milk storage", breast),
            ("i pumped 4 hours ago and left it on the nightstand, is it good", breast), ("i pumped at 10pm and forgot to put it in the fridge", breast), ("is 5 day old breast milk ok", breast), ("breastmilk fridge 5 days", breast), ("4 hours on the counter breast milk", breast),
            ("does breast milk need to be thrown out after 4 days", breast), ("how old can breast milk be", breast), ("i can't remember how long the breast milk was in the fridge", breast),
            ("how long does breast milk last in the freezer", breastFrozen), ("can I refreeze thawed milk", breastFrozen), ("how long is thawed breast milk good for", breastFrozen), ("how do I thaw frozen milk", breastFrozen), ("when should I freeze my milk", breastFrozen),
            ("how long does formula last", formula), ("how long is an open can of formula good", formula), ("does formula expire", formula), ("how long is powdered formula good after opening", formula),
            ("how long is mixed formula good", mixedFormula), ("how long can a bottle of formula sit out", mixedFormula), ("I made formula last night, is it still ok", mixedFormula), ("can I make bottles of formula and keep them in the fridge", mixedFormula),
            ("can I reuse her bottle", [Milk.started]), ("she didn't finish her bottle can I save it", [Milk.started]), ("can I put the rest of her bottle in the fridge", [Milk.started]), ("she drank half, how long is the bottle good", [Milk.started]),
            ("she drank from the bottle an hour ago can i use the rest", [Milk.started]), ("do i need to throw away the rest of the formula", [Milk.started]),
            ("can i warm up a bottle twice", [Milk.started, Milk.warming, Milk.breastWarmed, Milk.formulaRoom]), ("can i rewarm breast milk", [Milk.started, Milk.warming, Milk.breastWarmed]),
            ("can I microwave a bottle", [Milk.warming]), ("how do I warm breast milk", [Milk.warming]), ("can she drink cold milk", [Milk.warming]), ("is the milk too hot", [Milk.warming]), ("how hot should a bottle be", [Milk.warming]),
            ("can I add fresh milk to cold milk", [Milk.mixing]), ("can i combine milk from different pumping sessions", [Milk.mixing]), ("can i mix todays milk with yesterdays milk", [Milk.mixing]), ("which milk should I use first", [Milk.oldestFirst]),
            ("is powdered formula ok for a newborn", [Milk.powderNotSterile]),
        ] { XCTAssertEqual(asked(question), lines, question) }
    }

    /// The log's, hers, or something else's.
    func testAskSaysNothingOfThemOtherwise() {
        for question in ["how much milk is in the freezer", "how many ounces are in my stash", "how much formula did she have today", "how many bottles did she have", "when did I last pump", "did I add milk to the freezer today", "is there any milk in the freezer", "when was her last bottle",
                         "how long after a bottle can she sleep", "how long should I keep her upright after a bottle", "how long between bottles", "how long since her last bottle", "how long does it take her to finish a bottle", "how long should I keep her on formula", "how long did the bottle take",
                         "how long does formula keep her full", "is formula ok for her", "is it still ok to give her a bottle at night", "can she still have a bottle at 11 months", "when can she stop drinking formula", "she didn't finish her bottle is that ok", "she never finishes her bottles",
                         "she can't keep milk down", "how much milk should she drink", "can she have cow's milk", "how long is whole milk good", "is the bottle of Tylenol still good", "how long is her medicine good after opening", "can I leave a water bottle in the car", "how do I sterilize bottles in the microwave",
                         "can I mix breast milk and formula", "which bottle did she like first", "How did Mia sleep last night?", "is she eating enough", "she feels hot after her bottle", "log 3 oz of milk", "how many days of milk do I have in the freezer",
                         "how do i keep my milk supply up", "how long does milk stay in her stomach", "should i throw out her old bottles and nipples", "how old can she be to have milk", "is a 5 month old ok with formula", "can she have formula in may", "can she have another bottle, last one was 2 hours ago",
                         "is it safe to switch from breast milk to formula", "how long after wine can i give breast milk", "she left milk in the bottle again", "i pumped 4 oz this morning", "do we have milk in the fridge"] {
            XCTAssertEqual(asked(question), [], question)
        }
    }

    /// "Up to 4 days" alone is what somebody with a bottle from the nightstand must not read.
    func testNeverTheLongestTimeAlone() {
        let short = [Milk.started, Milk.breastRoom, Milk.breastWarmed, Milk.formulaRoom]
        for question in ["is this bottle still good", "how long does breast milk last in the freezer", "how long does breast milk last in the fridge", "how long does formula last in the fridge", "how long is thawed milk good", "how long is an open can of formula good", "how long can milk stay in the fridge",
                         "can I freeze milk", "is this milk still good", "can I reheat a bottle", "is frozen milk from June still good", "how long does formula last"] {
            let lines = asked(question)
            XCTAssertEqual(lines.first, Milk.started, question)
            XCTAssertTrue(lines.dropFirst().contains(where: short.contains), question)
        }
    }

    /// After her first birthday a bottle can be cow's milk.
    func testFromHerFirstBirthdayOnlyByName() {
        XCTAssertFalse(asked("is this bottle still good", months: 11).isEmpty)
        XCTAssertEqual(asked("is this bottle still good", months: 12), [])
        XCTAssertEqual(asked("how long can breast milk sit out", months: 14), breast)
        XCTAssertEqual(asked("how long can a bottle of formula sit out", months: 12), mixedFormula)
        XCTAssertEqual(AskMilk.lines(for: "is this bottle still good", birthDate: nil, on: now), anyBottle, "she may be a newborn")
    }

    /// She has drunk it: whom to call for what, and not how long it would have kept.
    func testOldMilkSheHasDrunk() {
        let lines = [Milk.drankOldSeen, Milk.drankOldCall, Milk.drankOldOften]
        for question in ["she drank old milk", "she drank spoiled milk", "I gave her spoiled milk", "she drank milk that sat out all night", "she had expired formula", "is it bad that she drank old milk", "I fed her formula from yesterday", "she drank a bottle that was out for 5 hours",
                         "i accidentally gave her a bottle that sat out overnight", "she finished a bottle that had been left out all night", "what if she drank spoiled milk", "will old milk make her sick", "is spoiled milk dangerous", "the milk was sour and she drank it", "Mia drank a bottle that was left out", "she drank curdled milk"] {
            XCTAssertEqual(asked(question), lines, question)
            XCTAssertEqual(asked(question, months: 14), [Milk.drankOldCall, Milk.drankOldOften], question)
        }
        XCTAssertEqual(asked("she drank half of an old bottle can i give her the rest"), lines + [Milk.started])
        // Ordinary milk, however it is told.
        for question in ["she had a bottle last night", "she had a bottle and a bad night", "she had a bad bottle feeding", "she drank her milk and was out in the car", "she had a bottle and was out by 8", "she had her bottle 3 hours ago", "she had a bottle, is it bad to give another", "how much milk did she drink yesterday", "she took a bottle from grandma yesterday"] {
            XCTAssertEqual(asked(question), [], question)
        }
        XCTAssertEqual(asked("she drank some and it sat out, can I give her the rest of the bottle"), [Milk.started])
        XCTAssertFalse(asked("can i give her old milk").contains(Milk.drankOldCall), "she hasn't had it")
    }

    /// The page that calls it mostly harmless is about children, and says nothing of a baby this young.
    func testUnderThreeMonthsNobodySaysThatItIsHarmless() {
        for birth in [born(0), born(2)] { XCTAssertEqual(AskMilk.lines(for: "she drank old milk", birthDate: birth, on: now), [Milk.drankOldSeen, Milk.drankOldCall]) }
        XCTAssertEqual(AskMilk.lines(for: "she drank old milk", birthDate: nil, on: now), [Milk.drankOldSeen, Milk.drankOldCall])
        XCTAssertFalse(Milk.sections(months: 2).flatMap(\.lines).contains(Milk.drankOldOften))
    }

    /// The Guide's lines on what is wrong come first, and nothing takes them back.
    func testIfSheIsIllTheCardForThatComesFirst() {
        for (days, months) in [(30, 1), (120, 4), (300, 10)] {
            let stage = Guidance.stage(forAgeDays: days)
            for question in ["she drank sour milk and is throwing up", "she drank old milk and has a fever", "she had expired formula and won't eat", "I gave her spoiled milk and now she's limp"] {
                let topics = AskEmergencies.topics(for: question, ageDays: days, in: .unitedStates), hasSigns = AskSafety.hasSigns(question, stage: stage, in: .unitedStates)
                XCTAssertTrue(hasSigns, question)
                let lines = AskMilk.lines(for: question, birthDate: born(months), isEmergency: !topics.isEmpty, hasSigns: hasSigns, on: now)
                XCTAssertFalse(lines.contains(Milk.drankOldOften), question)
                let reply = AskSafety.guideReply(for: question, stage: stage, ageDays: days, milk: lines, in: .unitedStates)
                XCTAssertFalse(reply.help.isEmpty && reply.emergencies.isEmpty, question)
                XCTAssertEqual(reply.emergencies.map(\.id), topics.map(\.id), question)
            }
            XCTAssertFalse(AskSafety.hasSigns("she drank old milk", stage: stage, in: .unitedStates))
        }
    }

    /// As a parent on the way to daycare or work needs it.
    func testOnTheWay() {
        for question in ["can i take breast milk to daycare in a cooler", "how long does milk last in a cooler bag", "how do i travel with breast milk", "how long is pumped milk good at work"] {
            let lines = asked(question)
            XCTAssertTrue(lines.contains(Milk.onTheWay) && lines.contains(Milk.breastRoom), question)
        }
        XCTAssertFalse(asked("is this bottle still good").contains(Milk.onTheWay))
    }

    func testTheGuideAnswers() {
        let stage = Guidance.stage(forAgeDays: 90), question = "is this bottle still good"
        let reply = AskSafety.guideReply(for: question, stage: stage, ageDays: 90, milk: asked(question), in: .unitedStates)
        XCTAssertTrue(reply.list.isEmpty)
        XCTAssertTrue(reply.text.hasPrefix("This is what the Guide says about that"))
        XCTAssertTrue(reply.text.contains(AskSafety.ifWorried))
        XCTAssertFalse(AskSafety.guideReply(for: question, stage: stage, ageDays: 90, in: .unitedStates).list.isEmpty, "nothing was found")
    }

    func testEmergenciesStayAsTheyWere() {
        for question in ["is this bottle still good", "how long can breast milk sit out", "can I microwave a bottle", "can I reuse her bottle"] {
            XCTAssertTrue(AskEmergencies.topics(for: question, ageDays: 90, in: .unitedStates).isEmpty, question)
        }
        let burned = "I burned her mouth with hot milk"
        XCTAssertFalse(AskEmergencies.topics(for: burned, ageDays: 90, in: .unitedStates).isEmpty)
        XCTAssertEqual(AskMilk.lines(for: burned, birthDate: born(3), isEmergency: true, on: now), [])
    }
}
