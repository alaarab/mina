import CoreData
import XCTest
@testable import Mina

/// What the AAP's pages say about a newborn's weight, wherever Mina shows one.
/// Leo was born on March 3, 2026 at 3,500 g.
final class NewbornWeightTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private var persistence: PersistenceController!
    private var unit: String?

    override func setUpWithError() throws {
        unit = Prefs.defaults.string(forKey: Prefs.bodyUnitKey)
        Prefs.defaults.set(BodyUnit.metric.rawValue, forKey: Prefs.bodyUnitKey)
        persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = persistence.container.viewContext
        baby = try logbook.createBaby(name: "Leo", birthDate: at(0, 5), in: context)
    }

    override func tearDown() { Prefs.defaults.set(unit, forKey: Prefs.bodyUnitKey) }

    /// `day` 0 is the birthday.
    private func at(_ day: Int, _ hour: Int = 12) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 3 + day, hour: hour))! }

    @discardableResult
    private func weigh(_ grams: Double, _ day: Int, _ hour: Int = 12) throws -> LogEntry {
        var draft = EntryDraft(kind: .growth, startedAt: at(day, hour))
        draft.weightGrams = grams
        return try logbook.add(draft, to: baby, in: context)
    }

    private func birth(_ grams: Double = 3500, fromHerBirthday: Bool = true) -> BirthWeight {
        BirthWeight(grams: grams, at: at(fromHerBirthday ? 0 : 1, 6), isFromHerBirthday: fromHerBirthday)
    }

    private func advice(_ grams: Double, day: Int, birth: BirthWeight? = nil) -> WeightAdvice? {
        WeightAdvice(grams: grams, on: at(day), birth: birth ?? self.birth(), birthDate: at(0, 5), unit: .metric)
    }

    private func facts(_ now: Date) -> TodayFacts { TodayFacts(baby: baby, now: now, logbook: logbook, in: context) }

    /// The birth weight has nothing to be held against, nor does one from before it.
    func testTheBirthWeightItselfSaysNothing() {
        XCTAssertNil(advice(3500, day: 0, birth: BirthWeight(grams: 3500, at: at(0), isFromHerBirthday: true)))
        XCTAssertNil(WeightAdvice(grams: 3000, on: at(16), birth: nil, birthDate: at(0)), "and without one there is nothing to say")
    }

    // MARK: What is said

    func testTheNormalLossIsCalledThat() throws {
        let said = try XCTUnwrap(advice(3300, day: 3))
        XCTAssertEqual(said.text, "By these two weights she is 6% under her birth weight, 3.5 kg. That is expected: newborns lose up to 8–10% in the first days, and start gaining at about 5 days old.")
        XCTAssertFalse(said.isCall)
        XCTAssertFalse(said.spoken.contains("–"), "a speaker reads the dash as nothing at all")
        XCTAssertTrue(said.spoken.contains("8 to 10%"))
    }

    func testWhereTheLinesAre() throws {
        // 3,220 g is 8%, 3,150 g is 10%.
        XCTAssertTrue(try XCTUnwrap(advice(3220, day: 3)).text.contains("That is expected"))
        let edge = try XCTUnwrap(advice(3150, day: 3))
        XCTAssertFalse(edge.isCall)
        XCTAssertTrue(edge.text.hasSuffix("10% under her birth weight, 3.5 kg. That is at the edge: newborns should lose no more than 8–10%. If you aren't sure, ask her pediatrician."), edge.text)
        let over = try XCTUnwrap(advice(3140, day: 3))
        XCTAssertTrue(over.isCall)
        XCTAssertEqual(over.text, "By these two weights she is more than 10% under her birth weight, 3.5 kg. Newborns should lose no more than 8–10%: call her pediatrician.")
        XCTAssertTrue(try XCTUnwrap(advice(3080, day: 3)).text.contains("12% under"))
        XCTAssertTrue(try XCTUnwrap(advice(3140, day: 8)).isCall, "nor a week later")
    }

    /// Past five days she should be gaining, so the loss is no longer simply expected.
    func testInTheSecondWeek() throws {
        let said = try XCTUnwrap(advice(3300, day: 9))
        XCTAssertFalse(said.isCall)
        XCTAssertTrue(said.text.hasSuffix("Newborns start gaining at about 5 days old, and should be back to their birth weight by 2 weeks. If she isn't gaining yet, call her pediatrician within 24 hours."), said.text)
        XCTAssertFalse(said.text.contains("expected"))
        XCTAssertEqual(advice(3180, day: 5)?.advice, said.advice, "9% down, it is the gaining that counts by now")
    }

    func testStillUnderItAtTwoWeeks() throws {
        XCTAssertFalse(try XCTUnwrap(advice(3400, day: 13)).isCall)
        let said = try XCTUnwrap(advice(3400, day: 14))
        XCTAssertTrue(said.isCall)
        XCTAssertEqual(said.text, "By these two weights she is still 3% under her birth weight, 3.5 kg. By 2 weeks she should be back to it: call her pediatrician within 24 hours.")
        XCTAssertTrue(try XCTUnwrap(advice(3400, day: 60)).isCall)
    }

    func testBackToIt() throws {
        XCTAssertEqual(advice(3500, day: 10)?.text, "By these two weights she is back to her birth weight, 3.5 kg.")
        XCTAssertEqual(advice(3700, day: 16)?.text, "By these two weights she is above her birth weight, 3.5 kg.")
        XCTAssertNil(advice(4200, day: 30), "by then it is no news")
    }

    /// 7 lb 11 oz is 3,487 g: typed from a slip in kilograms, she has lost nothing.
    func testHalfAnOunceIsNoLoss() throws {
        XCTAssertEqual(advice(3487, day: 14)?.isCall, false)
        XCTAssertEqual(advice(3487, day: 14)?.brief, "back to birth weight")
        XCTAssertEqual(advice(3485, day: 14)?.isCall, true)
        XCTAssertEqual(advice(3485, day: 14)?.brief, "less than 1% under birth weight")
    }

    /// By the day after she can have lost some, so what sounds like good news leaves that open.
    func testAgainstTheDayAfterItNamesTheDay() throws {
        let after = birth(3400, fromHerBirthday: false)
        let said = try XCTUnwrap(advice(3300, day: 3, birth: after)).text
        XCTAssertEqual(said, "By these two weights she is 3% under the 3.4 kg logged the day after she was born. Newborns lose up to 8–10% in the first days, and start gaining at about 5 days old. If she was heavier at birth, add that weight on her birthday.")
        XCTAssertTrue(try XCTUnwrap(advice(3400, day: 12, birth: after)).text.hasSuffix("If she was heavier at birth, add that weight on her birthday."))
        XCTAssertTrue(try XCTUnwrap(advice(3300, day: 14, birth: after)).isCall)
    }

    func testInPounds() throws {
        let said = try XCTUnwrap(WeightAdvice(grams: 3300, on: at(3), birth: birth(), birthDate: at(0), unit: .imperial))
        XCTAssertTrue(said.text.contains("her birth weight, 7 lb 11.5 oz."), said.text)
    }

    // MARK: Where it is said

    func testARowSaysItUnderEachWeight() throws {
        let first = try weigh(3500, 0, 6), third = try weigh(3300, 3), last = try weigh(3400, 15)
        XCTAssertNil(facts(at(15, 13)).line(under: first))
        XCTAssertEqual(facts(at(15, 13)).line(under: third)?.text, "6% under birth weight")
        let line = try XCTUnwrap(facts(at(15, 13)).line(under: last))
        XCTAssertEqual(line.text, "3% under birth weight: call her pediatrician")
        XCTAssertTrue(line.isCall)
        XCTAssertTrue(Spoken.entry(last, unit: .milliliters, facts: facts(at(15, 13))).contains("3% under birth weight: call her pediatrician"))
    }

    /// Weighed again, or four weeks on, whom to call about it isn't news.
    func testOnlyHerNewestWeightIsWorthACall() throws {
        try weigh(3500, 0, 6)
        let second = try weigh(3400, 15)
        XCTAssertEqual(facts(at(43, 13)).line(under: second)?.isCall, true)
        XCTAssertEqual(facts(at(44, 13)).line(under: second)?.text, "3% under birth weight")
        try weigh(3700, 20)
        XCTAssertEqual(facts(at(20, 13)).line(under: second)?.isCall, false)
    }

    func testSiriSaysWhatTheSheetWould() throws {
        try weigh(3500, 0, 6)
        let reply = try LogWeightIntent.record(grams: 3400, for: baby, in: context, logbook: logbook, now: at(14))
        XCTAssertEqual(reply, "Logged 3.4 kg for Leo. By these two weights she is still 3% under her birth weight, 3.5 kg. By 2 weeks she should be back to it: call her pediatrician within 24 hours.")
        XCTAssertEqual(logbook.latestWeight(for: baby, in: context)?.grams, 3400)
    }

    func testSiriAddsNothingWithoutABirthWeight() throws {
        XCTAssertEqual(try LogWeightIntent.record(grams: 3400, for: baby, in: context, logbook: logbook, now: at(14)), "Logged 3.4 kg for Leo.")
    }

    /// The facts, for the one who would be called.
    func testTheReportHasTheFactsAndNoCall() throws {
        try weigh(3500, 0, 6)
        try weigh(3400, 15)
        let growth = logbook.entries(for: baby, from: .distantPast, in: context)
        let report = ReportContent(babyName: "Leo", birthDate: baby.birthDate, age: "", stats: [], entries: [], growth: growth, milestones: [], unit: .milliliters)
        let section = try XCTUnwrap(report.sections.first { $0.title == "Growth" })
        XCTAssertTrue(section.lines[0].contains("3% under birth weight"), "\(section.lines)")
        XCTAssertFalse(section.lines.contains { $0.contains("call") })
    }

    func testAskIsToldWhatTheSheetSays() throws {
        try weigh(3500, 0, 6)
        for day in [4, 6, 8, 10] { try weigh(3300, day) }
        try weigh(3400, 15)
        let entries = try AskContext.entries(for: baby, in: context, now: at(16))
        let data = AskContext.build(babyName: "Leo", birthDate: baby.birthDate, entries: entries, unit: .milliliters, now: at(16), in: .unitedStates)
        XCTAssertTrue(data.contains(": 3% under birth weight, 3.5 kg. By 2 weeks she should be back to it: call her pediatrician within 24 hours."), data)
        let old = AskContext.build(babyName: "Leo", birthDate: baby.birthDate, entries: entries, unit: .milliliters, now: at(50), in: .unitedStates)
        XCTAssertFalse(old.contains("under birth weight"))
    }
}
