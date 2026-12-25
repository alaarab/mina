import XCTest
@testable import Mina

/// The second set of answers under "Questions parents ask": diarrhea, how to take a temperature, pacifiers, eyes, thrush,
/// a flat head, crying when a parent leaves, and visitors.
final class MoreParentQuestionsTests: XCTestCase {
    private let calendar = Calendar.current
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func born(_ months: Int) -> Date { calendar.date(byAdding: .day, value: -3, to: calendar.date(byAdding: .month, value: -months, to: now)!)! }
    private func ids(_ question: String, _ months: Int) -> [String] {
        AskQuestions.answers(for: question, birthDate: born(months), on: now, in: .unitedStates).compactMap { answer in ParentQuestions.all.first { $0.title == answer.title }?.id }
    }
    private func lines(_ id: String, _ months: Int) -> [String] { ParentQuestions.all.first { $0.id == id }?.lines(months: months, in: .unitedStates) ?? [] }

    private let added = ["diarrhea", "temperature", "pacifier", "eyes", "thrush", "flat-head", "separation", "visitors"]

    /// Beside the three ways of `ParentQuestionsTests`.
    func testMoreWaysOfAsking() {
        let asked: [(String, Int, String)] = [
            ("diarrhea", 14, "her poop is watery"), ("diarrhea", 14, "can I give her pedialyte"), ("diarrhea", 20, "she has a stomach bug"), ("diarrhea", 9, "her diapers are watery and green"),
            ("temperature", 3, "where should I put the thermometer"), ("temperature", 3, "which thermometer is best for a newborn"), ("temperature", 30, "is an ear thermometer accurate"),
            ("pacifier", 1, "when can I give her a paci"), ("pacifier", 20, "how do I stop her sucking her thumb"),
            ("eyes", 0, "there's goop in the corner of her eye"), ("eyes", 14, "her eye is crusty and stuck shut"), ("eyes", 14, "is it pink eye"),
            ("thrush", 2, "her tongue is white"), ("thrush", 2, "what are the white spots on her tongue"),
            ("flat-head", 3, "her head looks flat on one side"), ("flat-head", 3, "does she need a helmet"), ("flat-head", 3, "what is the soft spot"),
            ("separation", 10, "she cries every time I leave the room"), ("separation", 14, "she cries at daycare drop off"), ("separation", 9, "she is so clingy"), ("separation", 10, "she screams when I leave her at daycare"),
            ("visitors", 0, "can grandma hold her if she has a cough"), ("visitors", 0, "should people wash their hands before holding her"),
        ]
        for (id, months, question) in asked { XCTAssertTrue(ids(question, months).contains(id), "\(question): \(ids(question, months))") }
    }

    /// Words these share with something else.
    func testWhatTheyAreNotFor() {
        let asked: [(Int, String)] = [
            (2, "what temperature should the bath be"), (2, "what temperature should her room be"), (2, "how warm should the milk be"), (2, "her temperature is 99.5 under her arm"),
            (2, "she got bleach in her eye"), (2, "she follows me with her eyes"), (2, "when do her eyes change color"), (2, "yellow in the whites of her eyes"),
            (2, "how do I log a doctor visit"), (2, "when is her next visit"), (2, "she sucks on her fist, is she hungry"), (2, "can she sleep flat on her back"),
            (14, "does she need a bike helmet"), (14, "when should she wave goodbye"), (14, "white noise for sleep"), (14, "she drank white paint"), (14, "I have diarrhea, can I nurse her"), (14, "she had pedialyte at 3"), (2, "does everyone around her need to be quiet"),
        ]
        for (months, question) in asked { XCTAssertEqual(ids(question, months).filter(added.contains), [], question) }
    }

    /// Where they give a limit it is the one the Guide has.
    func testTheyAgreeWithTheGuide() {
        for months in 0..<3 {
            let last = lines("temperature", months).last ?? ""
            for part in ["100.4°F (38°C)", "99°F (37.2°C)", "day or night"] { XCTAssertTrue(last.contains(part), "\(months) months: \(part)") }
            XCTAssertTrue(Guidance.armpitFeverUnderThreeMonths.contains("99°F (37.2°C)") && Guidance.feverUnderThreeMonths.contains("100.4°F (38°C)"))
        }
        for months in 3..<6 { XCTAssertTrue(lines("temperature", months).last?.contains("within 24 hours") ?? false) }
        for months in 3..<72 { XCTAssertTrue(lines("temperature", months).last?.contains("104°F (40°C)") ?? false) }
        // No water, and nothing in its place without her pediatrician, before 6 months.
        for months in 0..<6 {
            XCTAssertFalse(lines("diarrhea", months).contains { $0.contains("teaspoon") })
            // In her first month it's a sign of illness.
            let call = months == 0 ? "In her first month, call her pediatrician now about any diarrhea" : "Before 6 months, call her pediatrician about any diarrhea"
            XCTAssertTrue(lines("diarrhea", months).contains { $0.hasPrefix(call) })
        }
        for months in 0..<24 { XCTAssertTrue(lines("diarrhea", months).last?.contains("sunken soft spot") ?? false, "\(months) months") }
        XCTAssertTrue(lines("pacifier", 2).contains { $0.contains("no sugar, honey") })
        XCTAssertTrue(lines("flat-head", 2).contains { $0.contains("on her back") }, "to sleep, whatever the shape of her head")
    }

    /// In her first months an eye is not waited out.
    func testANewbornsEyeIsSeenNow() {
        for months in 0..<3 {
            XCTAssertTrue(lines("eyes", months).last?.contains("Call her pediatrician now") ?? false)
            XCTAssertFalse(lines("eyes", months).contains { $0.contains("by itself") })
        }
    }

    /// The CDC, the NIH and what is in its library. The limits they repeat from the Guide have their pages there.
    func testTheirPages() {
        XCTAssertEqual(Set(added).subtracting(ParentQuestions.all.map(\.id)), [])
        for question in ParentQuestions.all where added.contains(question.id) {
            XCTAssertFalse(question.sources.isEmpty, question.id)
            for source in question.sources {
                XCTAssertTrue(["https://www.cdc.gov/", "https://safetosleep.nichd.nih.gov/", "https://pmc.ncbi.nlm.nih.gov/"].contains { source.url.hasPrefix($0) }, source.url)
            }
        }
    }

    /// "She cries when I walk away" is about her, "can I walk away when she cries" about the parent.
    func testWalkingAway() {
        XCTAssertEqual(ids("she cries when I walk away", 10), ["separation"])
        XCTAssertEqual(ids("can I walk away when she won't stop crying", 2).first, "too-much")
    }
}
