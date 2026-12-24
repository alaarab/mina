import XCTest
@testable import Mina

/// Whom to call and when. The words were checked against the AAP's pages one by
/// one; these keep a later edit from turning them into something else.
final class EmergenciesTests: XCTestCase {
    private var lines: [Emergencies.Line] { Emergencies.topics.flatMap(\.lines) }
    private func text(_ id: String) throws -> String {
        try XCTUnwrap(Emergencies.topics.first { $0.id == id }).lines.map(\.text).joined(separator: " ")
    }

    func testEveryLineNamesTheAAPPageItCameFrom() {
        XCTAssertEqual(Set(Emergencies.topics.map(\.id)).count, Emergencies.topics.count)
        for line in lines {
            XCTAssertFalse(line.sources.isEmpty, line.text)
            XCTAssertTrue(line.text.hasSuffix(".") || line.text.hasSuffix("1-800-222-1222."), line.text)
        }
        for source in Emergencies.Source.allCases {
            let url = URL(string: source.url)
            XCTAssertEqual(url?.scheme, "https", source.url)
            XCTAssertEqual(url?.host, "www.healthychildren.org", source.url)
            XCTAssertTrue(lines.contains { $0.sources.contains(source) }, "\(source.title) backs no line")
        }
    }

    /// Whom to call, never whether to: a frightened parent reads the first half of a sentence.
    func testNothingSaysToWaitOrHowToTreatHer() {
        for text in lines.map(\.text) + [Emergencies.ifInDanger, Emergencies.numbers] {
            for word in ["wait", "24 hours", "tomorrow", "office hours", "at home", "watch her", "usually", "most ", "rare", "unlikely", "probably", "normal", "honey", "CPR", "teaspoon", " mL", " mg", "rinse", "minutes", "ice", "his "] {
                XCTAssertFalse(text.localizedCaseInsensitiveContains(word) && !(word == "ice" && text.contains("twice")), "“\(word)” in: \(text)")
            }
        }
    }

    func testTheHardestOnesSayWhereToGo() throws {
        for id in ["breathing", "seizure", "unresponsive", "head", "swallowed", "poison", "burn"] { XCTAssertTrue(try text(id).contains("all 911"), id) }
        XCTAssertTrue(try text("breathing").contains("blue, purple or gray"))
        XCTAssertTrue(try text("head").contains("Under 1 year: call her pediatrician or get care now after any head injury."))
        XCTAssertTrue(try text("battery").contains("hospital emergency department now"))
        XCTAssertTrue(try text("battery").contains("you think she did"), "nobody may have seen it")
        XCTAssertTrue(try text("swallowed").contains("emergency department now for a magnet"))
        XCTAssertTrue(try text("poison").contains("Don't make her vomit."))
        XCTAssertTrue(try text("poison").contains("even if she shows no signs"))
    }

    /// The buttons ring the numbers the words give, and only a tap rings them.
    func testTheNumbersToTapAreTheNumbersInTheText() throws {
        XCTAssertEqual(Emergencies.calls.map(\.url), ["tel:911", "tel:18002221222"])
        for call in Emergencies.calls {
            let digits = String(call.url.drop { $0 != ":" }.dropFirst())
            XCTAssertEqual(call.title.filter(\.isNumber), digits)
            XCTAssertNotNil(URL(string: call.url))
        }
        XCTAssertTrue(try text("poison").contains("1-800-222-1222"))
        for topic in Emergencies.topics {
            XCTAssertEqual(topic.calls.first, .emergency, topic.id)
            XCTAssertEqual(topic.calls.contains(.poisonControl), topic.id == "poison", topic.id)
            XCTAssertTrue(topic.numbers.hasPrefix("911, or your local emergency number."), topic.id)
            XCTAssertEqual(topic.numbers.contains("Poison Control is a US number"), topic.id == "poison", topic.id)
        }
    }

    /// Read at 3 AM: nothing over a couple of lines on a phone.
    func testLinesAreShort() {
        for line in lines { XCTAssertLessThanOrEqual(line.text.count, 190, line.text) }
        for topic in Emergencies.topics { XCTAssertLessThanOrEqual(topic.lines.count, 6, topic.id) }
    }
}
