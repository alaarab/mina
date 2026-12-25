import XCTest
@testable import Mina

/// What a toddler's parent asks under "Questions parents ask": night terrors, brushing her teeth, daycare with a cold, juice and water.
final class ToddlerQuestionsTests: XCTestCase {
    private let calendar = Calendar.current
    private let now = Date(timeIntervalSince1970: 1_790_000_000)

    private func born(_ months: Int) -> Date { calendar.date(byAdding: .day, value: -3, to: calendar.date(byAdding: .month, value: -months, to: now)!)! }
    private func ids(_ question: String, _ months: Int) -> [String] {
        AskQuestions.answers(for: question, birthDate: born(months), on: now, in: .unitedStates).compactMap { answer in ParentQuestions.all.first { $0.title == answer.title }?.id }
    }
    private func lines(_ id: String, _ months: Int) -> [String] { ParentQuestions.all.first { $0.id == id }?.lines(months: months, in: .unitedStates) ?? [] }

    private let added = ["night-terrors", "toothbrushing", "daycare-cold", "drinks"]

    /// Beside the three ways of `ParentQuestionsTests`.
    func testMoreWaysOfAsking() {
        let asked: [(String, Int, String)] = [
            ("night-terrors", 30, "are these night terrors"), ("night-terrors", 30, "she had a nightmare"), ("night-terrors", 24, "she screams in her sleep"), ("night-terrors", 24, "she was crying in her sleep and didn't know me"), ("night-terrors", 40, "she woke up terrified"),
            ("toothbrushing", 19, "she bites the toothbrush and cries"), ("toothbrushing", 24, "brushing her teeth is a battle"), ("toothbrushing", 24, "she hates getting her teeth brushed"), ("toothbrushing", 30, "she clamps her mouth shut when I brush her teeth"),
            ("daycare-cold", 20, "she's sick, should I send her to daycare"), ("daycare-cold", 20, "when can she go back to daycare after a fever"), ("daycare-cold", 20, "should I keep her home with a cold"), ("daycare-cold", 4, "is daycare ok with a cough"),
            ("drinks", 13, "can she have juice"), ("drinks", 26, "does she need more water when it's hot out"), ("drinks", 24, "is chocolate milk ok"), ("drinks", 14, "what should she drink"), ("drinks", 30, "can she drink tea"), ("drinks", 20, "she won't drink water"),
        ]
        for (id, months, question) in asked { XCTAssertTrue(ids(question, months).contains(id), "\(question): \(ids(question, months))") }
    }

    /// Words these share with something else.
    func testWhatTheyAreNotFor() {
        let asked: [(Int, String)] = [
            (24, "she fell asleep at 7"), (24, "she sleeps through the night"), (24, "she won't go to sleep at night"), (24, "she screams when I put her down at night"), (24, "she woke up screaming from her nap"), (28, "she has a screaming fit every night at bath time"), (24, "does she know her name"),
            (24, "how often should I brush her teeth"), (24, "how much toothpaste should we use"), (24, "she won't let me brush her hair"), (24, "is she getting her molars"),
            (24, "she caught a cold at daycare"), (24, "she came back from daycare with a cough"), (24, "she cries at daycare drop off"), (24, "she bit a kid at daycare"), (24, "when did she have a fever"),
            (24, "she drank bath water"), (24, "is the water too hot for her bath"), (24, "she loves playing with water"), (24, "how much milk does she need"), (24, "how much juice did she have today"), (24, "can prune juice help her poop"), (24, "she has water in her ear"),
            (24, "can I drink coffee while breastfeeding"), (24, "I need more water when pumping"), (24, "I'm sick, can I take her to daycare"), (24, "she spilled juice on her shirt"),
        ]
        for (months, question) in asked { XCTAssertEqual(ids(question, months).filter(added.contains), [], question) }
    }

    /// "She bites the toothbrush" isn't biting.
    func testAToothbrushIsNoOneToBite() {
        XCTAssertEqual(ids("she bites the toothbrush and cries", 20), ["toothbrushing"])
        XCTAssertEqual(ids("she bites her brother", 20), ["tantrums"])
    }

    /// "Pink eye, can she go to school": the answer on pink eye says when.
    func testPinkEyeStaysHomeToo() {
        XCTAssertEqual(ids("pink eye can she go to school", 30).first, "eyes")
        for months in 3..<72 { XCTAssertTrue(lines("eyes", months).contains { $0.contains("Keep her home from daycare or school") }, "\(months)") }
        for months in 0..<3 { XCTAssertFalse(lines("eyes", months).contains { $0.contains("Keep her home") }, "\(months)") }
    }

    /// Where the Guide has a limit it is that one.
    func testTheyAgreeWithTheGuide() {
        for months in 12..<72 {
            XCTAssertTrue(lines("drinks", months).contains { $0.contains("no more than 4 oz (120 ml) a day") })
            XCTAssertTrue(lines("drinks", months).first?.contains("16 to 24 oz (480 to 720 ml)") ?? false)
        }
        XCTAssertFalse(ParentQuestions.at(months: 11).contains { $0.id == "drinks" }, "no juice before her first birthday")
        for months in 1..<3 { XCTAssertTrue(lines("daycare-cold", months).last?.contains("any fever under 3 months: call her pediatrician now") ?? false) }
        for months in 1..<72 {
            // The CDC's rule, and not only that she has no fever.
            XCTAssertTrue(lines("daycare-cold", months).first?.contains("getting better for 24 hours") ?? false)
            XCTAssertTrue(lines("daycare-cold", months).last?.contains("ribs pulling in, or blue or gray lips: call 911") ?? false)
        }
        XCTAssertTrue(lines("night-terrors", 24).last?.contains("jerk in a rhythm, call 911") ?? false)
    }

    /// A handout of the AAP is on www.aap.org.
    func testTheirPages() {
        XCTAssertEqual(Set(added).subtracting(ParentQuestions.all.map(\.id)), [])
        for question in ParentQuestions.all where added.contains(question.id) {
            for source in question.sources {
                XCTAssertTrue(["https://www.cdc.gov/", "https://www.aap.org/", "https://pmc.ncbi.nlm.nih.gov/"].contains { source.url.hasPrefix($0) }, source.url)
                XCTAssertNotNil(URL(string: source.url), source.url)
            }
        }
    }

    /// What may be a seizure keeps its card above the answer.
    func testAnEmergencyStaysOnTop() {
        for question in ["she screams at night and her arms and legs are jerking", "she woke up screaming and can't breathe", "she can't go to daycare, she's having trouble breathing with her cold"] {
            XCTAssertFalse(AskEmergencies.topics(for: question, ageDays: 800, in: .unitedStates).isEmpty, question)
        }
    }
}
