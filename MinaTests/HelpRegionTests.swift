import XCTest
@testable import Mina

/// Mina is in every country's App Store. A button that rings 911 is right in two of
/// them, and the lines above it have to say what the button does.
final class HelpRegionTests: XCTestCase {
    private let ages = [0, 6, 20, 60, 200, 400, 900]
    private let usNumbers = ["911", "988", "800", "833", "1222", "6262", "Poison Control"]

    func testItGoesByThePhonesRegion() {
        XCTAssertEqual(HelpRegion(Locale(identifier: "en_US").region), .unitedStates)
        XCTAssertEqual(HelpRegion(Locale(identifier: "es_US").region), .unitedStates, "the language doesn't matter")
        XCTAssertEqual(HelpRegion(Locale(identifier: "fr_CA").region), .canada)
        for id in ["en_GB", "de_DE", "en_AU", "es_MX", "ja_JP"] { XCTAssertEqual(HelpRegion(Locale(identifier: id).region), .elsewhere, id) }
        XCTAssertEqual(HelpRegion(nil), .elsewhere, "nobody knows which number is right")
    }

    // MARK: Buttons

    func testWhatCanBeTapped() {
        for poison in [true, false] {
            XCTAssertEqual(HelpRegion.unitedStates.numbers(poison: poison).calls.map(\.title), poison ? ["Call 911", "Call Poison Control: 1-800-222-1222"] : ["Call 911"])
            XCTAssertEqual(HelpRegion.canada.numbers(poison: poison).calls.map(\.url), ["tel:911"])
            // An iPad may have nothing to call with, and the button then does nothing.
            for region in HelpRegion.allCases {
                let numbers = region.numbers(poison: poison), onPad = numbers.note(onPad: true)
                XCTAssertEqual(numbers.note(onPad: false), numbers.note)
                XCTAssertEqual(onPad == numbers.note, numbers.calls.isEmpty, onPad)
            }
            XCTAssertEqual(HelpRegion.elsewhere.numbers(poison: poison).calls.map(\.url), [], "no button at all")
        }
    }

    /// Where nothing can be tapped, the words are the first thing on the card.
    func testWhereThereIsNoButtonTheWordsComeFirst() {
        for region in HelpRegion.allCases {
            for poison in [true, false] {
                let numbers = region.numbers(poison: poison)
                XCTAssertEqual(numbers.first, numbers.calls.isEmpty ? "Call your local emergency number." : nil)
                XCTAssertEqual(numbers.poison?.contains("your local poison center"), poison && region != .unitedStates ? true : nil)
            }
        }
        XCTAssertEqual(HelpRegion.elsewhere.numbers(poison: true).poison, "For poisons: your local poison center, or emergency services.")
        XCTAssertEqual(HelpRegion.elsewhere.numbers(poison: false).note, "In the US: 911, and Poison Control at 1-800-222-1222.", "for an American whose phone is set to another region")
        for region in [HelpRegion.unitedStates, .canada] { XCTAssertTrue(region.numbers(poison: true).note.hasPrefix("911, or your local emergency number."), "a phone abroad is still set to its own region") }
    }

    /// The region is a setting. It can't tell anyone where she is.
    func testNothingSaysWhereSheIs() {
        for region in HelpRegion.allCases {
            for text in everything(in: region) + [region.numbers(poison: true).note] {
                for claim in ["you are in", "you're in", "she's in the", "your country", "where you live", "in Canada", "outside the US"] { XCTAssertFalse(text.localizedCaseInsensitiveContains(claim), text) }
            }
        }
    }

    // MARK: Every line

    /// Everything Mina shows or says that tells a parent whom to call.
    private func everything(in region: HelpRegion) -> [String] {
        var all = [region.text(Emergencies.detail), region.text(Emergencies.ifInDanger), AskSafety.ifWorried]
        for days in ages {
            let stage = Guidance.stage(forAgeDays: days)
            all += Emergencies.topics(ageDays: days, in: region).flatMap { $0.aloud + [$0.title] + $0.groups.map(\.title) + $0.lines.map(\.text) }
            all += region.whenToGetHelp(stage)
            for question in questions {
                let topics = AskEmergencies.topics(for: question, ageDays: days, in: region)
                all += topics.flatMap(\.aloud) + AskSafety.aboveTheAnswer(to: question, stage: stage, emergencies: topics, in: region) + [AskSafety.whoToCall(topics, in: region)]
                let reply = AskSafety.guideReply(for: question, stage: stage, ageDays: days, in: region)
                all += reply.emergencies.flatMap(\.aloud) + reply.help + [reply.text] + reply.list
            }
        }
        return all
    }

    private let questions = ["she can't breathe", "her lips are blue", "she had a seizure", "I can't wake her", "she fell off the bed", "she swallowed a battery", "she swallowed a coin", "she drank bleach", "bleach in her eye", "she breathed in fumes",
                             "she burned her hand", "she won't stop bleeding", "she went underwater", "she's vomiting blood", "she's dehydrated", "a purple rash", "she sleeps a lot today", "her vomit is green", "she has a fever", "yellow skin",
                             "her poop is white", "she won't stop crying", "she has a rash", "asdf"]

    func testNoLineAsksForANumberThatMayRingNobody() {
        for region in [HelpRegion.canada, .elsewhere] {
            for text in everything(in: region) {
                for number in usNumbers where !(region == .canada && number == "911") { XCTAssertFalse(text.contains(number), "\(region): \(text)") }
                XCTAssertFalse(text.contains("emergency services or your local poison") || text.contains("emergency services, or emergency services"), text)
            }
        }
    }

    /// The same lines, each still saying to call somebody.
    func testNoLineIsLostOnTheWay() {
        for days in ages {
            let written = Emergencies.topics(ageDays: days, in: .unitedStates)
            for region in [HelpRegion.canada, .elsewhere] {
                let topics = Emergencies.topics(ageDays: days, in: region)
                XCTAssertEqual(topics.map(\.id), written.map(\.id))
                XCTAssertEqual(topics.map { $0.lines.map(\.sources) }, written.map { $0.lines.map(\.sources) })
                XCTAssertEqual(topics.map { $0.groups.map(\.step) }, written.map { $0.groups.map(\.step) })
            }
            let calls = { (region: HelpRegion, word: String) in Emergencies.topics(ageDays: days, in: region).flatMap(\.groups).filter { $0.title.hasPrefix(word) }.count }
            XCTAssertEqual(calls(.unitedStates, "Call 911 if"), calls(.elsewhere, "Call emergency services if"))
            XCTAssertEqual(calls(.canada, "Call 911 if"), calls(.elsewhere, "Call emergency services if"))
        }
        XCTAssertEqual(HelpRegion.elsewhere.text(Emergencies.Step.poisonControl.title), "Call your local poison center, or emergency services, now if")
        XCTAssertEqual(HelpRegion.canada.text(Emergencies.Step.poisonControl.title), "Call your local poison center, or 911, now if")
        XCTAssertEqual(HelpRegion.elsewhere.text(Emergencies.Step.firstThenPoisonControl.title), "Do this first, then call your local poison center, or emergency services")
        XCTAssertEqual(HelpRegion.elsewhere.text(Emergencies.detail), "When to call emergency services or a poison center")
        XCTAssertEqual(HelpRegion.elsewhere.whenToGetHelp(Guidance.stage(forAgeDays: 20))[4], "Blue or grey lips, tongue or face: call emergency services.")
    }

    func testInTheUSEverythingReadsAsItWasWritten() {
        XCTAssertEqual(Emergencies.topics(ageDays: 400, in: .unitedStates).map(\.aloud), Emergencies.topics.map(\.aloud))
        XCTAssertEqual(HelpRegion.unitedStates.whenToGetHelp(Guidance.stage(forAgeDays: 20)), Guidance.callTheDoctor)
        XCTAssertEqual(HelpRegion.unitedStates.whenToGetHelp(Guidance.stage(forAgeDays: 400)), Guidance.olderCallTheDoctor)
        XCTAssertEqual(HelpRegion.unitedStates.whenToGetHelp(nil), Guidance.callTheDoctor)
    }

    // MARK: Learning & play

    func testTheHotlinesForAParent() throws {
        let written = try XCTUnwrap(Development.notes.first { $0.id == "parents" })
        XCTAssertEqual(HelpRegion.unitedStates.note(written).tryThis, written.tryThis)
        XCTAssertEqual(HelpRegion.unitedStates.note(written).calls.count, 3)
        for region in [HelpRegion.canada, .elsewhere] {
            let note = region.note(written)
            XCTAssertTrue(note.tryThis.hasPrefix("If low mood or worry won't lift, tell your doctor or midwife. If you might hurt yourself or her, call"), "a person first, not a line")
            // The US lines are there to read, and said to be that.
            let parts = note.tryThis.components(separatedBy: "In the US, ")
            XCTAssertEqual(parts.count, 2)
            XCTAssertTrue(parts[1].contains("1-833-852-6262"))
            for number in usNumbers where !(region == .canada && ["911", "988"].contains(number)) { XCTAssertFalse(parts[0].contains(number), number) }
            XCTAssertEqual(note.calls.map(\.url), region == .canada ? ["tel:988"] : [])
            XCTAssertEqual(note.found, written.found)
        }
        for note in Development.notes where note.id != "parents" { XCTAssertEqual(HelpRegion.elsewhere.note(note).tryThis, note.tryThis) }
    }

    func testAskShowsAndReadsThemTheSameWay() {
        for (region, isTheirs) in [(HelpRegion.unitedStates, true), (.canada, false), (.elsewhere, false)] {
            let note = AskDevelopment.find(for: "I can't do this anymore", birthDate: nil, in: region)?.notes.first
            XCTAssertEqual(note?.id, "parents")
            XCTAssertEqual(note.map { AskDevelopment.inFull($0).contains("Hotline is free and open day and night") }, isTheirs)
        }
    }

    /// The model gets no 911 to repeat either.
    func testTheModelIsToldTheSame() {
        for days in ages {
            let birth = Date(timeIntervalSinceNow: -Double(days) * 86_400)
            let abroad = AskContext.build(babyName: "Mina", birthDate: birth, entries: [], unit: .milliliters, in: .elsewhere)
            XCTAssertTrue(abroad.contains("When to get help: "))
            XCTAssertFalse(abroad.contains("911"), abroad)
            XCTAssertTrue(AskContext.build(babyName: "Mina", birthDate: birth, entries: [], unit: .milliliters, in: .unitedStates).contains("911"))
        }
        for text in [AskContext.instructions, AskContext.emergencyRules, AskDevelopment.rules] { for number in usNumbers { XCTAssertFalse(text.contains(number)) } }
    }
}

// MARK: - For the other tests

/// The rest of the tests are about what is matched and how much fits, in the words
/// as written: the US ones. The app itself always has to say which it wants.
extension AskEmergencies {
    static func topics(for question: String, ageDays: Int?) -> [Emergencies.Topic] { topics(for: question, ageDays: ageDays, in: .unitedStates) }
}

extension AskSafety {
    static func help(for question: String, stage: GuideStage?) -> [String] { help(for: question, stage: stage, in: .unitedStates) }
    static func aboveTheAnswer(to question: String, stage: GuideStage?, emergencies: [Emergencies.Topic]) -> [String] {
        aboveTheAnswer(to: question, stage: stage, emergencies: emergencies, in: .unitedStates)
    }
    static func guideReply(for question: String, stage: GuideStage?, ageDays: Int? = nil, development: AskDevelopment.Found? = nil) -> GuideReply {
        guideReply(for: question, stage: stage, ageDays: ageDays, development: development, in: .unitedStates)
    }
}

extension AskDevelopment {
    static func find(for question: String, birthDate: Date?, on date: Date = .now) -> Found? { find(for: question, birthDate: birthDate, on: date, in: .unitedStates) }
}

extension AskContext {
    static func build(babyName: String, birthDate: Date?, entries: [LogEntry], unit: VolumeUnit, now: Date = .now, development: AskDevelopment.Found? = nil) -> String {
        build(babyName: babyName, birthDate: birthDate, entries: entries, unit: unit, now: now, development: development, in: .unitedStates)
    }
}
