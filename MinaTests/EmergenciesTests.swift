import XCTest
@testable import Mina

/// Whom to call and when. The words were checked against the AAP's pages one by
/// one; these keep a later edit from turning them into something else.
final class EmergenciesTests: XCTestCase {
    /// The list on top is how a topic is found. "Other reasons" says nothing by
    /// itself, and what stands under it has to be in there, in every region.
    func testTheListOnTopSaysWhatIsInEachTopic() throws {
        XCTAssertEqual(Set(Emergencies.topics.map(\.title)).count, Emergencies.topics.count, "a title is tapped to get to one topic")
        for region in HelpRegion.allCases {
            let topics = Emergencies.topics(ageDays: 400, in: region), other = try XCTUnwrap(topics.first { $0.id == "other" })
            let hint = try XCTUnwrap(other.hint), lines = other.lines.map(\.text).joined(separator: " ").lowercased()
            for word in hint.lowercased().components(separatedBy: CharacterSet.letters.inverted) where word.count > 1 && word != "vomiting" && word != "that" {
                XCTAssertTrue(lines.contains(word.hasSuffix("s") ? String(word.dropLast()) : word), "\(word), \(region)")
            }
            XCTAssertTrue(lines.contains("vomits blood"))
            XCTAssertEqual(hint.components(separatedBy: ", ").count, other.lines.count, "one for each line")
        }
    }

    private var lines: [Emergencies.Line] { Emergencies.topics.flatMap(\.lines) }
    private func text(_ id: String) throws -> String {
        try XCTUnwrap(Emergencies.topics.first { $0.id == id }).aloud.joined(separator: " ")
    }

    func testEveryLineNamesThePageItCameFrom() {
        XCTAssertEqual(Set(Emergencies.topics.map(\.id)).count, Emergencies.topics.count)
        for line in lines {
            XCTAssertFalse(line.sources.isEmpty, line.text)
            XCTAssertTrue(line.text.hasSuffix(".") || line.text.hasSuffix("1-800-222-1222."), line.text)
        }
        for source in Emergencies.Source.allCases {
            let url = URL(string: source.url)
            XCTAssertEqual(url?.scheme, "https", source.url)
            XCTAssertEqual(url?.host, [.aap: "www.healthychildren.org", .cdc: "www.cdc.gov", .journals: "pmc.ncbi.nlm.nih.gov"][source.publisher], source.url)
            XCTAssertTrue(lines.contains { $0.sources.contains(source) }, "\(source.title) backs no line")
        }
    }

    /// Whom to call, never whether to: a frightened parent reads the first half of a sentence.
    /// What to do is only what the pages tell a parent to, and never a dose, CPR or a hold for choking.
    func testNothingSaysToWaitOrGivesADoseOrCPR() {
        for text in Emergencies.topics.flatMap(\.aloud) + [Emergencies.ifInDanger] + HelpRegion.allCases.map({ $0.numbers(poison: true).note }) {
            for word in ["wait", "24 hours", "tomorrow", "office hours", "at home", "watch her", "usually", "most ", "rare", "unlikely", "probably", "it's normal", "is normal", "are normal", "honey", "CPR", "teaspoon", " mL", " mg", "back blows", "thrust", "compress", "breaths", "ice ", " his "] {
                XCTAssertFalse(text.localizedCaseInsensitiveContains(word), "“\(word)” in: \(text)")
            }
        }
    }

    /// The instructions there are, each in one place.
    func testWhatToDoIsOnlyWhatThePagesTellAParentToDo() throws {
        XCTAssertTrue(try text("seizure").contains("on the floor, with her head and body turned to the side. Don't put anything in her mouth."), "the whole sentence, not half of it")
        XCTAssertTrue(try text("contact").contains("hold the eyelid open and pour a steady stream of room-temperature water into the inner corner for 15 minutes"))
        XCTAssertTrue(try text("contact").contains("take off her clothes and rinse the skin with lukewarm water for at least 15 minutes"))
        XCTAssertTrue(try text("contact").contains("outside or into fresh air immediately"))
        XCTAssertTrue(try text("newborn").contains("Don't give her any fever medicine before she's been seen."))
        for topic in Emergencies.topics where !["contact", "bite"].contains(topic.id) { XCTAssertFalse(topic.aloud.joined().contains("minutes"), topic.id) }
    }

    /// The most urgent first, the same way round everywhere, and nothing under two headings of one kind.
    func testWhomToCallIsAlwaysInTheSameOrder() {
        for topic in Emergencies.topics {
            let steps = topic.groups.map(\.step.rawValue)
            XCTAssertEqual(steps, steps.sorted(), topic.id)
            XCTAssertEqual(Set(steps).count, steps.count, topic.id)
            XCTAssertFalse(topic.groups.contains { $0.lines.isEmpty }, topic.id)
            XCTAssertEqual(topic.groups.first?.step, ["battery", "eye"].contains(topic.id) ? .emergencyDepartment : .call911, topic.id)
        }
    }

    // MARK: Her first month

    func testANewbornsSignsComeFirstInHerFirstMonthAndStayInTheListAfterIt() {
        for days in [nil, -3, 0, 6, 30] as [Int?] { XCTAssertEqual(Emergencies.topics(ageDays: days, in: .unitedStates).first?.id, "newborn", "\(days ?? -99)") }
        for days in [31, 200, 900] {
            XCTAssertEqual(Emergencies.topics(ageDays: days, in: .unitedStates).first?.id, "breathing")
            XCTAssertEqual(Emergencies.topics(ageDays: days, in: .unitedStates).last?.id, "newborn")
        }
        for days in [6, 200] { XCTAssertEqual(Set(Emergencies.topics(ageDays: days, in: .unitedStates).map(\.id)), Set(Emergencies.topics.map(\.id)), "none left out") }
    }

    func testANewbornsSignsAreUnderWhomThePageSaysToCall() throws {
        let newborn = try XCTUnwrap(Emergencies.topics.first { $0.id == "newborn" })
        func lines(_ step: Emergencies.Step) -> String { newborn.groups.filter { $0.step == step }.flatMap(\.lines).map(\.text).joined(separator: " ") }
        for sign in ["can't be woken", "isn't moving", "very weak", "grunt with each breath", "tongue or face look blue or gray"] { XCTAssertTrue(lines(.call911).contains(sign), sign) }
        for sign in ["vomit is green", "floppy", "moves less", "suck is weak", "weak or strange cry"] { XCTAssertTrue(lines(.emergencyDepartment).contains(sign), sign) }
        for sign in ["coughing, diarrhea or vomiting", "woken for feeds", "can't finish them", "sweats during feeds", "sleeps more", "arms or legs look pale, blue or gray", "soft spot", "below 96.8°F (36.0°C)"] {
            XCTAssertTrue(lines(.pediatrician).contains(sign), sign)
        }
        XCTAssertEqual(newborn.summary?.text, "If how she looks or acts changes and it's not normal, call now.")
        XCTAssertTrue(lines(.pediatrician).contains("100.4°F (38°C) or higher") && Guidance.callTheDoctor[0].contains("100.4°F (38°C) or higher"), "one limit for a fever in the whole app")
    }

    func testTheHardestOnesSayWhereToGo() throws {
        for id in ["breathing", "seizure", "unresponsive", "head", "swallowed", "poison", "contact", "burn", "other", "newborn"] { XCTAssertTrue(try text(id).contains("all 911"), id) }
        XCTAssertTrue(try text("breathing").contains("blue, purple or gray"))
        XCTAssertTrue(try text("head").contains("Call her pediatrician or get care now if: She's under 1 year old, after any head injury."))
        XCTAssertTrue(try text("battery").contains("hospital emergency department now"))
        XCTAssertTrue(try text("battery").contains("you think she did"), "nobody may have seen it")
        XCTAssertTrue(try text("swallowed").contains("emergency department now if: She swallowed a magnet, or you think she did."))
        XCTAssertTrue(try text("poison").contains("Don't make her vomit."))
        XCTAssertTrue(try text("poison").contains("even if she shows no signs"))
    }

    /// The buttons ring the numbers the words give, and only a tap rings them.
    func testTheNumbersToTapAreTheNumbersInTheText() throws {
        let calls = HelpRegion.unitedStates.numbers(poison: true).calls
        XCTAssertEqual(calls.map(\.url), ["tel:911", "tel:18002221222"])
        for call in calls {
            let digits = String(call.url.drop { $0 != ":" }.dropFirst())
            XCTAssertEqual(call.title.filter(\.isNumber), digits)
            XCTAssertNotNil(URL(string: call.url))
        }
        XCTAssertTrue(try text("poison").contains("1-800-222-1222"))
        for topic in Emergencies.topics {
            let numbers = HelpRegion.unitedStates.numbers(poison: topic.callsPoisonControl)
            XCTAssertEqual(numbers.calls.first, .emergency, topic.id)
            XCTAssertEqual(numbers.calls.contains(.poisonControl), ["poison", "contact"].contains(topic.id), topic.id)
            XCTAssertTrue(numbers.note.hasPrefix("911, or your local emergency number."), topic.id)
            XCTAssertEqual(numbers.note.contains("Poison Control is a US number"), ["poison", "contact"].contains(topic.id), topic.id)
        }
    }

    /// Read at 3 AM: nothing over a couple of lines on a phone.
    func testLinesAreShort() {
        for line in lines { XCTAssertLessThanOrEqual(line.text.count, 190, line.text) }
        for topic in Emergencies.topics {
            for group in topic.groups { XCTAssertLessThanOrEqual(group.lines.count, 6, "\(topic.id), \(group.step.title)") }
        }
    }
}
