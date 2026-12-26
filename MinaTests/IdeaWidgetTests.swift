import CoreData
import XCTest
@testable import Mina

/// The widget with the idea of the day: that it agrees with Today, that small gets
/// a whole idea, and what it says while there is none.
final class IdeaWidgetTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var selected: UUID?
    private lazy var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    override func setUp() {
        selected = Prefs.selectedBabyID
        Prefs.selectedBabyID = nil
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
    }

    override func tearDown() {
        Prefs.selectedBabyID = selected
        logbook = nil
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @discardableResult private func baby(_ name: String, born: Date) throws -> Baby { try logbook.createBaby(name: name, birthDate: born, in: context) }

    private func cards(at now: Date, logOpened: Bool = true) -> [IdeaCard] {
        IdeaCard.load(logbook: logbook, context: context, logOpened: logOpened, now: now, calendar: calendar)
    }

    // MARK: Which idea

    /// Through both clock changes, and past her third birthday.
    func testMediumHasTodaysIdeaEveryDay() throws {
        // As it was saved: a birthday is a day where the phone is, wherever this runs.
        let born = try baby("Ada", born: date(2026, 1, 10)).birthDate
        for week in 0..<180 {
            for card in cards(at: calendar.date(byAdding: .day, value: week * 7, to: date(2026, 1, 10, 15))!) {
                XCTAssertEqual(card.text, DailyIdea.pick(birthDate: born, on: card.date, calendar: calendar))
                XCTAssertTrue(card.isIdea)
            }
        }
    }

    func testSmallHasTheSameOneWhenItIsShortEnough() {
        let born = date(2026, 1, 10)
        for day in 0..<1200 {
            let now = calendar.date(byAdding: .day, value: day, to: date(2026, 1, 10, 9))!
            let ideas = Development.checklist(birthDate: born, on: now, calendar: calendar).ideas
            let long = DailyIdea.pick(birthDate: born, on: now, calendar: calendar)!
            let short = DailyIdea.pickShort(birthDate: born, on: now, calendar: calendar)!
            XCTAssertTrue(ideas.contains(short), "a whole idea from the list for her age")
            XCTAssertLessThanOrEqual(short.count, DailyIdea.shortLength)
            if long.count <= DailyIdea.shortLength { XCTAssertEqual(short, long) }
        }
    }

    /// Or a small widget would have nothing to show, or the same thing for months.
    func testEveryAgeHasShortIdeasAndEachGetsItsTurn() {
        for (index, list) in Development.checklists.enumerated() {
            let short = Set(list.ideas.filter { $0.count <= DailyIdea.shortLength })
            XCTAssertGreaterThan(short.count, 1, list.age)
            let from = index == 0 ? 0 : Development.checklists[index - 1].month + 1
            let born = calendar.date(byAdding: .month, value: -from, to: date(2026, 6, 1))!
            let shown = (0..<25).map { DailyIdea.pickShort(birthDate: born, on: calendar.date(byAdding: .day, value: $0, to: date(2026, 6, 1, 9))!, calendar: calendar)! }
            XCTAssertEqual(Set(shown), short, list.age)
        }
    }

    /// The longest has to fit in medium, on the smallest iPhone with the text at its default size.
    func testNoIdeaIsTooLongForMedium() {
        for list in Development.checklists { for idea in list.ideas { XCTAssertLessThanOrEqual(idea.count, 180, idea) } }
    }

    func testNeverAMilestone() {
        let milestones = Set(Development.checklists.flatMap { list in list.milestones.flatMap(\.items) + list.milestones.flatMap(\.items).map(list.label) })
        XCTAssertTrue(milestones.isDisjoint(with: Development.checklists.flatMap(\.ideas)))
    }

    // MARK: When it changes

    func testItChangesAtMidnightForAWeek() throws {
        try baby("Ada", born: date(2026, 1, 10))
        let shown = cards(at: date(2026, 3, 5, 21))
        XCTAssertEqual(shown.map(\.date), [date(2026, 3, 5, 21)] + (6...11).map { date(2026, 3, $0) }, "the clocks go forward on the 8th")
        for (one, next) in zip(shown, shown.dropFirst()) { XCTAssertNotEqual(one.text, next.text) }
    }

    /// She is 3 months old on April 10, and from then on the list for 4 months is hers.
    func testItMovesOnWithHerAge() throws {
        try baby("Ada", born: date(2026, 1, 10))
        let shown = cards(at: date(2026, 4, 7, 12))
        XCTAssertTrue(Development.checklists[0].ideas.contains(shown[0].text))
        XCTAssertTrue(Development.checklists[1].ideas.contains(try XCTUnwrap(shown.last).text))
    }

    // MARK: Whose

    func testHerNameOnlyWhenThereIsMoreThanOneBaby() throws {
        let ada = try baby("Ada", born: date(2026, 1, 10))
        XCTAssertNil(cards(at: date(2026, 3, 1))[0].name)

        let ben = try baby("Ben", born: date(2024, 1, 10))
        Prefs.selectedBabyID = ben.id
        let bens = cards(at: date(2026, 3, 1))[0]
        XCTAssertEqual(bens.name, "Ben")
        XCTAssertEqual(bens.text, DailyIdea.pick(birthDate: ben.birthDate, on: date(2026, 3, 1), calendar: calendar))

        Prefs.selectedBabyID = ada.id
        XCTAssertEqual(cards(at: date(2026, 3, 1))[0].name, "Ada", "the one on screen in Mina")
    }

    // MARK: No idea

    func testWithoutALogItSaysWhatTheOthersSay() throws {
        XCTAssertEqual(cards(at: date(2026, 3, 1)).map(\.text), [WidgetTimeline.notice(logOpened: true)])
        let locked = cards(at: date(2026, 3, 1), logOpened: false)
        XCTAssertEqual(locked.map(\.text), [WidgetTimeline.notice(logOpened: false)])
        XCTAssertEqual(locked.map(\.shortText), locked.map(\.text))
        XCTAssertFalse(locked[0].isIdea, "a tap only opens Mina")
    }

    /// Half of the log is open, and the baby this phone is on isn't in it.
    func testNotTheIdeaForHerSister() throws {
        try baby("Ada", born: date(2026, 1, 10))
        Prefs.selectedBabyID = UUID()
        XCTAssertEqual(cards(at: date(2026, 3, 1), logOpened: false).map(\.text), [WidgetTimeline.notice(logOpened: false)])
    }

    func testWithoutABirthdayItAsksForIt() throws {
        try baby("Ada", born: date(2026, 1, 10)).birthDate = nil
        let shown = cards(at: date(2026, 3, 1))
        XCTAssertEqual(Set(shown.map(\.text)), [IdeaCard.noBirthday])
        XCTAssertEqual(shown.map(\.shortText), shown.map(\.text))
        XCTAssertFalse(shown[0].isIdea)
    }

    /// Her partner is a few hours ahead, where it is her birthday already.
    func testBeforeSheIsBornItWaitsForTheDay() throws {
        try baby("Ada", born: date(2026, 3, 2, 12))
        let shown = cards(at: date(2026, 3, 1, 22))
        XCTAssertEqual(shown[0].text, IdeaCard.notBorn)
        XCTAssertFalse(shown[0].isIdea)
        XCTAssertTrue(shown[1].isIdea)
        XCTAssertTrue(Development.checklists[0].ideas.contains(shown[1].text))
    }

    /// Off on Today, where it came by itself. This one a parent has put there.
    func testTurningItOffOnTodayLeavesTheWidget() throws {
        let before = Prefs.defaults.object(forKey: DailyIdea.onKey)
        defer { Prefs.defaults.set(before, forKey: DailyIdea.onKey) }
        try baby("Ada", born: date(2026, 1, 10))
        Prefs.defaults.set(false, forKey: DailyIdea.onKey)
        XCTAssertTrue(cards(at: date(2026, 3, 1))[0].isIdea)
    }

    func testWhatTheGalleryShowsIsNobodysAndFitsInSmall() {
        XCTAssertNil(IdeaCard.sample.name)
        XCTAssertTrue(Development.checklists.flatMap(\.ideas).contains(IdeaCard.sample.text))
        XCTAssertEqual(IdeaCard.sample.shortText, IdeaCard.sample.text)
        XCTAssertLessThanOrEqual(IdeaCard.sample.text.count, DailyIdea.shortLength)
        XCTAssertLessThanOrEqual(max(IdeaCard.noBirthday.count, IdeaCard.notBorn.count), DailyIdea.shortLength)
    }

    // MARK: The tap

    func testTheTapWaitsItsTurn() {
        XCTAssertEqual(RootAlert.next(sharingError: "Offline", mergeError: nil, mergeResult: nil, offer: nil, ideas: true), .sharing("Offline"))
        XCTAssertEqual(RootAlert.next(sharingError: nil, mergeError: nil, mergeResult: "3 entries", offer: nil, gone: "Ben", ideas: true), .ideas, "just asked for, before what can wait")
        XCTAssertNil(RootAlert.next(sharingError: nil, mergeError: nil, mergeResult: nil, offer: nil, ideas: false))
    }
}
