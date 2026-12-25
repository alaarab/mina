import XCTest
@testable import Mina

/// The learning and play screen: which age it opens on, and that its words
/// line up with the Guide's and stay safe to act on.
final class DevelopmentTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }

    private func month(months: Int, days: Int = 0) throws -> Int {
        let birth = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 10, hour: 15)))
        let now = try XCTUnwrap(calendar.date(byAdding: DateComponents(month: months, day: days), to: birth))
        return Development.checklist(birthDate: birth, on: now, calendar: calendar).month
    }

    func testItOpensOnTheAgeComingUpAndStaysThroughThatCheckup() throws {
        XCTAssertEqual(try month(months: 0), 2)
        XCTAssertEqual(try month(months: 2), 2, "the 2-month visit")
        XCTAssertEqual(try month(months: 2, days: 27), 2)
        XCTAssertEqual(try month(months: 3), 4)
        XCTAssertEqual(try month(months: 4, days: 10), 4)
        XCTAssertEqual(try month(months: 5), 6)
        XCTAssertEqual(try month(months: 7), 9)
        XCTAssertEqual(try month(months: 13), 15)
        XCTAssertEqual(try month(months: 36), 36)
        XCTAssertEqual(try month(months: 60), 36, "nothing later to show")
        XCTAssertEqual(Development.checklist(birthDate: nil).month, 2)
    }

    func testAMilestoneTickedInTheGuideIsTickedHereToo() {
        let labels = Development.checklists.flatMap { list in list.milestones.flatMap(\.items).map(list.label) }
        XCTAssertEqual(Set(labels).count, labels.count, "two milestones would share one date")
        let guide = Guidance.stages.flatMap(\.milestones).filter { $0.hasPrefix("By ") }
        XCTAssertEqual(guide.count, 15)
        for milestone in guide { XCTAssertTrue(labels.contains(milestone), milestone) }
    }

    func testEveryAgeHasIdeasAllFourAreasAndResearch() {
        XCTAssertEqual(Development.checklists.map(\.month), [2, 4, 6, 9, 12, 15, 18, 24, 30, 36])
        for list in Development.checklists {
            XCTAssertEqual(list.milestones.map(\.area), Development.Area.allCases, list.age)
            XCTAssertGreaterThanOrEqual(list.ideas.count, 4, list.age)
            XCTAssertGreaterThanOrEqual(Development.notes(month: list.month).count, 5, list.age)
        }
    }

    func testEveryNoteLinksItsSourcesAndSaysHowSureItIs() {
        XCTAssertEqual(Set(Development.notes.map(\.id)).count, Development.notes.count)
        for note in Development.notes {
            XCTAssertFalse(note.sources.isEmpty, note.id)
            XCTAssertFalse(note.howSure.isEmpty, note.id)
            for source in note.sources { XCTAssertEqual(URL(string: source.url)?.scheme, "https", source.url) }
        }
    }

    /// Advice that could do harm if it lost its caution.
    func testCautionsStayWithTheAdviceTheyBelongTo() throws {
        func note(_ id: String) throws -> Development.Note { try XCTUnwrap(Development.notes.first { $0.id == id }) }
        let allergens = try note("allergens")
        XCTAssertEqual(allergens.months.lowerBound, 4)
        for caution in ["Wait until she's ready for solids", "ask her clinician first", "Never give whole nuts"] {
            XCTAssertTrue(allergens.tryThis.contains(caution), caution)
        }
        XCTAssertTrue(try note("tummy").tryThis.contains("always be awake, with someone watching"))
        XCTAssertTrue(try note("parents").tryThis.contains("988"))
        XCTAssertTrue(Development.ifNotYet.contains("now rather than waiting"))
    }
}
