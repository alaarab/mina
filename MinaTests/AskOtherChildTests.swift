import CoreData
import XCTest
@testable import Mina

/// Two children, one log on screen. A right number under the wrong name is worse than none.
final class AskOtherChildTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() { logbook = Logbook(persistence: PersistenceController(inMemory: true)) }
    override func tearDown() { logbook = nil }

    private func baby(_ name: String, bornDaysAgo days: Int = 20) throws -> Baby {
        try logbook.createBaby(name: name, birthDate: Date.now.addingTimeInterval(-Double(days) * 86_400), in: context)
    }

    private func named(_ question: String, _ babies: [Baby]) -> String? {
        AskOtherChild.named(in: question, among: babies, shown: babies[0])?.displayName
    }

    func testAQuestionAboutTheOtherTwinIsNotAnsweredFromThisLog() throws {
        let babies = [try baby("Mina"), try baby("Olivia")]
        for question in ["How much did Olivia eat today?", "is olivia eating enough", "when was Olivia\u{2019}s last diaper", "did Mina or Olivia sleep more", "OLIVIA has a fever"] {
            XCTAssertEqual(named(question, babies), "Olivia", question)
        }
        for question in ["How much did Mina eat today?", "is she eating enough", "how do we store olive oil"] { XCTAssertNil(named(question, babies), question) }
        let reply = AskOtherChild.reply(about: babies[1], over: babies[0])
        XCTAssertTrue(reply.hasPrefix("This is Mina's log") && reply.contains("Pick Olivia under “Showing”"), reply)
    }

    func testNamesAsParentsTypeThem() throws {
        XCTAssertEqual(named("did Zoe sleep", [try baby("Mina"), try baby("Zoë Marie")]), "Zoë Marie", "no accent, no second name")
        let sisters = [try baby("Anna Lee"), try baby("Anna May")]
        XCTAssertNil(named("did Anna sleep", sisters), "could be either, and this one is on screen")
        XCTAssertEqual(named("did anna may sleep", sisters), "Anna May")
        XCTAssertNil(named("how is the baby", [try baby("Mina"), try baby("")]), "a log without a name")
        XCTAssertNil(named("how much did Mina eat", [try baby("Mina"), try baby("mina")]), "her second log")
    }

    /// "Will she sleep?" must not cost Will's twin the answer.
    func testANameThatIsAWord() throws {
        let babies = [try baby("Mina"), try baby("Will")]
        for question in ["Will she sleep through the night", "when will she wake up", "Will the fever go down"] { XCTAssertNil(named(question, babies), question) }
        for question in ["Did Will eat", "how long did Will sleep", "Will's last bottle", "Will slept badly"] { XCTAssertEqual(named(question, babies), "Will", question) }
    }

    /// Over a toddler's log, a newborn sibling's fever got the older child's line
    /// instead of "call right away, day or night".
    func testTheNewbornsFeverGetsTheNewbornsLine() throws {
        let toddler = try baby("Mina", bornDaysAgo: 600), newborn = try baby("Olivia", bornDaysAgo: 20)
        let question = "Olivia has a fever"
        let asked = try XCTUnwrap(AskOtherChild.named(in: question, among: [toddler, newborn], shown: toddler))
        XCTAssertEqual(AskSafety.help(for: question, stage: asked.guideStage()), [Guidance.callTheDoctor[0]])
        XCTAssertEqual(AskSafety.help(for: question, stage: toddler.guideStage()), [Guidance.olderCallTheDoctor[1]])
    }
}
