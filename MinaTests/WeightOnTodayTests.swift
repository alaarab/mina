import CoreData
import XCTest
@testable import Mina

/// 9% under her birth weight was on the growth sheet and under a row two days down, and Today said nothing.
/// Leo was born on March 3, 2026 at 3,500 g.
final class WeightOnTodayTests: XCTestCase {
    /// `day` 0 is the birthday, a Tuesday.
    private func at(_ day: Int, _ hour: Int = 12) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 3, day: 3 + day, hour: hour))! }

    private func line(_ grams: Double, on day: Int, now: Int? = nil, birth: BirthWeight? = nil) -> String? {
        let birth = birth ?? BirthWeight(grams: 3500, at: at(0, 6), isFromHerBirthday: true)
        return WeightAdvice.onToday(LoggedWeight(grams: grams, at: at(day), birth: birth), birthDate: at(0, 5), now: at(now ?? day, 21))
    }

    func testWhatIsSaid() {
        XCTAssertEqual(line(3185, on: 3), "Weighed today: 9% under birth weight. That is at the edge: newborns should lose no more than 8–10%. If you aren't sure, ask her pediatrician.")
        XCTAssertEqual(line(3115, on: 3, now: 4), "Weighed yesterday: 11% under birth weight. Newborns should lose no more than 8–10%: call her pediatrician.")
        XCTAssertEqual(line(3185, on: 6, now: 9), "Weighed on Monday: 9% under birth weight. Newborns start gaining at about 5 days old, and should be back to their birth weight by 2 weeks. If she isn't gaining yet, call her pediatrician within 24 hours.")
        XCTAssertEqual(line(3400, on: 14), "Weighed today: 3% under birth weight. By 2 weeks she should be back to it: call her pediatrician within 24 hours.")
        XCTAssertTrue(line(3115, on: 3, birth: BirthWeight(grams: 3500, at: at(1), isFromHerBirthday: false))?.contains("11% under her weight the day after birth. ") ?? false)
    }

    /// A dash is read as nothing at all.
    func testItIsReadAloudAsARange() {
        XCTAssertTrue(Spoken.text(line(3115, on: 3)!).contains("no more than 8 to 10%: call"))
    }

    /// "Lose no more than 8%-10%"
    func testTheUsualLossIsNotNews() {
        XCTAssertNil(line(3220, on: 3), "8%")
        XCTAssertNil(line(3300, on: 6))
        XCTAssertNil(line(3400, on: 13), "not two weeks yet")
        XCTAssertNil(line(3500, on: 14))
        XCTAssertNil(line(3800, on: 20))
        XCTAssertNil(WeightAdvice.onToday(nil, birthDate: at(0), now: at(3)))
        XCTAssertNil(WeightAdvice.onToday(LoggedWeight(grams: 3100, at: at(3), birth: nil), birthDate: at(0), now: at(3)), "nothing to hold it against")
    }

    func testItGoesAfterAWeek() {
        XCTAssertNotNil(line(3185, on: 3, now: 9))
        XCTAssertNil(line(3185, on: 3, now: 10))
        XCTAssertNil(line(3400, on: 14, now: 21))
        XCTAssertNil(line(3000, on: 700), "a digit too few")
    }

    /// Through the log, the way Today asks: her newest weight counts, and only that.
    func testANewerWeightTakesItAway() throws {
        let persistence = PersistenceController(inMemory: true), logbook = Logbook(persistence: persistence), context = persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Leo", birthDate: at(0, 5), in: context)
        func weigh(_ grams: Double, _ day: Int) throws {
            var draft = EntryDraft(kind: .growth, startedAt: at(day))
            draft.weightGrams = grams
            try logbook.add(draft, to: baby, in: context)
        }
        func said(_ day: Int) -> String? { WeightAdvice.onToday(logbook.latestWeight(for: baby, in: context), birthDate: baby.birthDate, now: at(day, 21)) }
        try weigh(3500, 0)
        XCTAssertNil(said(3))
        try weigh(3185, 3)
        XCTAssertNotNil(said(3))
        try weigh(3260, 4)
        XCTAssertNil(said(4), "7% now")
        try weigh(3400, 15)
        XCTAssertNotNil(said(16))
        try weigh(3520, 17)
        XCTAssertNil(said(17))
    }

    /// Beside the line on waking her it is one message.
    func testItJoinsTheOneOnWakingHer() {
        let now = at(3, 21), weight = LoggedWeight(grams: 3185, at: at(3), birth: BirthWeight(grams: 3500, at: at(0, 6), isFromHerBirthday: true)), summary = DaySummary()
        let goals = Goals.evaluate(summary: summary, lastFeed: at(3, 16), stage: Guidance.stage(forAgeDays: 3), ageDays: 3, weightGrams: weight.grams, weighedAt: weight.at, birth: weight.birth, now: now)
        let message = NewbornLog([], now: now).message(goals, summary: summary, weight: weight, birthDate: at(0, 5), ageDays: 3)
        XCTAssertEqual(message?.components(separatedBy: "\n"), ["Newborns should be woken to feed every 4 hours until they're back to birth weight.", line(3185, on: 3)!])
    }
}
