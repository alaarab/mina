import XCTest
@testable import Mina

/// Cards in the Guide that open another screen. "Visits & vaccines" said "Dates from her
/// birthday · tap to track"; which visit is next was somewhere down the list it opens.
final class GuideCardsTests: XCTestCase {
    private var calendar = Calendar(identifier: .gregorian)

    override func setUp() { calendar.timeZone = TimeZone(identifier: "America/New_York")! }

    private func day(_ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 9))! }

    /// As the phone writes it: "Jun 4", or "4 Jun".
    private func on(_ month: Int, _ day: Int) -> String {
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        (style.calendar, style.timeZone) = (calendar, calendar.timeZone)
        return self.day(month, day).formatted(style)
    }

    private func card(born: Date?, on now: Date, done: Set<String> = [], questions: Int = 0) -> String {
        let next = VisitQuestion.nextVisit(birthDate: born, now: now, calendar: calendar) { done.contains($0.id) }
        return VisitQuestion.card(next: next, birthDate: born, questions: questions, calendar: calendar)
    }

    func testItNamesTheNextVisitAndWhatToAskThere() {
        XCTAssertEqual(card(born: day(6, 1), on: day(6, 3)), "Next: 3–5 day checkup, around \(on(6, 4))")
        XCTAssertEqual(card(born: day(6, 1), on: day(7, 20), questions: 1), "Next: 2-month checkup, around \(on(8, 1)) · 1 question to ask")
        XCTAssertEqual(card(born: day(6, 1), on: day(8, 5), questions: 3), "Next: 2-month checkup, around \(on(8, 1)) · 3 questions to ask", "days late, it is still that one")
        XCTAssertEqual(card(born: day(6, 1), on: day(8, 5), done: ["checkup-2m"]), "Next: 4-month checkup, around \(on(10, 1))")
    }

    func testWithoutOneItSaysWhatIsThere() {
        XCTAssertEqual(card(born: nil, on: day(6, 3)), "Dates from her birthday")
        XCTAssertEqual(card(born: nil, on: day(6, 3), questions: 2), "2 questions to ask")
    }

    /// Two cards on food came first from six months on.
    func testWhereSheSleepsComesBeforeWhatSheMayEat() {
        for stage in Guidance.stages {
            let place: GuideStage.SafeSleepPlace? = stage.ageDays.lowerBound < 182 ? .underSleep : stage.ageDays.lowerBound < 365 ? .aboveSolids : nil
            XCTAssertEqual(stage.safeSleep, place, stage.title)
        }
    }

    func testTheSourcesAreAsTheirCardSays() {
        let academy = Guidance.sources.filter { $0.url.contains("healthychildren.org") || $0.url.contains("aap.org") }
        XCTAssertGreaterThan(academy.count * 2, Guidance.sources.count)
        XCTAssertTrue(GuideSources.detail.hasPrefix("\(Guidance.sources.count) pages"))
    }
}
