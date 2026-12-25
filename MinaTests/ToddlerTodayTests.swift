import CoreData
import XCTest
@testable import Mina

/// Today for a child of 14 months, and one of two and a half, in Mina since birth. It had
/// the six buttons of her first night: three for milk she no longer has, and lunch, a dose
/// and a fever behind "and more". What her family still logs has to stay where it is.
final class ToddlerTodayTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 5, day: 28, hour: 14))! }

    override func setUp() {
        super.setUp()
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
    }

    override func tearDown() {
        for key in [TodayLog.lastShiftKey, ShiftAlarmGap.hadShiftsKey] { Prefs.defaults.removeObject(forKey: key) }
        logbook = nil
        super.tearDown()
    }

    private func baby(months: Int) throws -> Baby {
        try logbook.createBaby(name: "Mina", birthDate: calendar.date(byAdding: .month, value: -months, to: calendar.startOfDay(for: now))!, in: context)
    }

    @discardableResult
    private func log(_ kind: EntryKind, daysAgo: Double, for baby: Baby, label: String = "") throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: now.addingTimeInterval(-daysAgo * 86_400))
        if kind == .bottle { draft.amountML = 120 }
        if kind.isTimed { draft.endedAt = draft.startedAt.addingTimeInterval(900) }
        draft.label = label
        return try logbook.add(draft, to: baby, in: context)
    }

    private func facts(_ baby: Baby) -> TodayFacts { TodayFacts(baby: baby, now: now, logbook: logbook, in: context) }

    private func layout(_ months: Int?, _ lately: Set<EntryKind>) -> TodayLayout { TodayLayout(months: months) { lately } }

    private static let first: [EntryKind] = [.bottle, .nursing, .diaper, .sleep, .pumping, .note]
    private static let menu: [EntryKind] = [.stash, .solid, .growth, .medicine, .tummyTime, .bath, .temperature]

    // MARK: The buttons

    /// At night, on one arm, a button is found by its place.
    func testBeforeSixMonthsNothingMoves() {
        for lately: Set<EntryKind> in [[], [.solid], [.nursing], Set(EntryKind.allCases)] {
            var asked = false
            let layout = TodayLayout(months: nil) { asked = true; return lately }
            XCTAssertEqual(layout.buttons, Self.first)
            XCTAssertEqual(layout.menu, Self.menu)
            XCTAssertEqual(layout.menuTitle, "Medicine, temperature, food and more")
            XCTAssertFalse(asked, "four weeks of a newborn's log are read for nothing")
        }
    }

    func testFoodGetsAButtonOnceItIsLoggedAndOneIsFree() {
        XCTAssertEqual(layout(6, [.bottle, .nursing, .diaper]).buttons, Self.first, "nobody has written down any food")
        XCTAssertEqual(layout(6, [.bottle, .diaper, .solid]).buttons, [.bottle, .solid, .diaper, .sleep, .pumping, .note], "nobody nurses her")
        XCTAssertEqual(layout(9, [.nursing, .diaper, .solid]).buttons, [.bottle, .nursing, .diaper, .sleep, .solid, .note], "nobody pumps")
        XCTAssertEqual(layout(9, [.bottle, .nursing, .pumping, .solid]).buttons, Self.first, "everything there is in use")
        XCTAssertEqual(layout(6, [.bottle, .solid]).menuTitle, "Medicine, temperature, nursing and more")
    }

    func testAToddlerHasFoodMedicineAndTemperatureOneTapAway() {
        let grown = layout(30, [.solid, .sleep, .note])
        XCTAssertEqual(grown.buttons, [.medicine, .solid, .diaper, .sleep, .temperature, .note])
        XCTAssertEqual(grown.menu, [.stash, .growth, .bath, .bottle, .nursing, .pumping])
        XCTAssertEqual(grown.menuTitle, "Bottle, nursing, growth and more")
        XCTAssertEqual(layout(12, []).buttons, grown.buttons, "with nothing logged for weeks, or yet")
    }

    func testWhatAFamilyStillLogsKeepsItsPlace() {
        XCTAssertEqual(layout(12, [.bottle, .nursing, .solid]).buttons, [.bottle, .nursing, .diaper, .sleep, .solid, .note])
        XCTAssertEqual(layout(12, [.nursing, .solid]).buttons, [.medicine, .nursing, .diaper, .sleep, .solid, .note])
        XCTAssertEqual(layout(12, [.bottle, .solid]).buttons, [.bottle, .solid, .diaper, .sleep, .medicine, .note])
        XCTAssertEqual(layout(24, [.bottle, .nursing, .pumping]).buttons, Self.first)
        XCTAssertTrue(layout(12, [.tummyTime]).menu.contains(.tummyTime))
    }

    /// Whatever they log and however old she is: six of them, each kind once, and nothing
    /// lost but tummy time. One in use never moves.
    func testNothingIsLostWhateverTheyLog() {
        let kinds: [EntryKind] = [.bottle, .nursing, .pumping, .solid, .tummyTime]
        for months in [nil, 6, 9, 12, 18, 24, 30, 36] as [Int?] {
            for mask in 0..<(1 << kinds.count) {
                let lately = Set(kinds.enumerated().filter { mask >> $0.offset & 1 == 1 }.map(\.element)), layout = layout(months, lately)
                XCTAssertEqual(layout.buttons.count, 6)
                let all = layout.buttons + layout.menu
                XCTAssertEqual(Set(all).count, all.count, "\(all)")
                XCTAssertEqual(Set(Self.first + Self.menu).subtracting(all), (months ?? 0) >= 12 && !lately.contains(.tummyTime) ? [.tummyTime] : [])
                for (place, kind) in Self.first.enumerated() where !([.bottle, .nursing, .pumping].contains(kind) && !lately.contains(kind)) {
                    XCTAssertEqual(layout.buttons[place], kind, "\(months ?? 0) months, \(lately)")
                }
            }
        }
    }

    /// From the log itself: four weeks without one, and the first one after that.
    func testItGoesByTheLastFourWeeks() throws {
        let mina = try baby(months: 14)
        try log(.nursing, daysAgo: 40, for: mina)
        try log(.bottle, daysAgo: 27, for: mina)
        try log(.solid, daysAgo: 0.1, for: mina)
        XCTAssertEqual(facts(mina).layout.buttons, [.bottle, .solid, .diaper, .sleep, .medicine, .note])
        try log(.nursing, daysAgo: 0.2, for: mina)
        XCTAssertEqual(facts(mina).layout.buttons, [.bottle, .nursing, .diaper, .sleep, .solid, .note])
        let ada = try baby(months: 3)
        try log(.solid, daysAgo: 1, for: ada)
        XCTAssertEqual(facts(ada).layout.buttons, Self.first)
    }

    // MARK: The tiles

    func testATileIsForWhatIsLogged() {
        XCTAssertEqual(layout(nil, []).tiles(foodsToday: 0), [.feeds, .diapers, .sleep])
        XCTAssertEqual(layout(nil, []).tiles(foodsToday: 1), [.food, .feeds, .diapers, .sleep])
        XCTAssertEqual(layout(9, []).tiles(foodsToday: 0), [.food, .feeds, .diapers, .sleep])
        XCTAssertEqual(layout(12, [.bottle, .solid, .diaper, .sleep]).tiles(foodsToday: 0), [.food, .feeds, .diapers, .sleep])
        XCTAssertEqual(layout(30, [.solid, .sleep, .medicine]).tiles(foodsToday: 2), [.food, .sleep])
        XCTAssertEqual(layout(30, [.nursing]).tiles(foodsToday: 0), [.feeds])
        XCTAssertEqual(layout(30, []).tiles(foodsToday: 0), [.food, .diapers, .sleep], "a new log")
    }

    // MARK: The first line

    /// "Last feed logged 5 months ago", over breakfast, lunch and a snack.
    func testTheFirstLineIsAboutHerLastMeal() throws {
        let mina = try baby(months: 14)
        let bottle = try log(.bottle, daysAgo: 0.3, for: mina), lunch = try log(.solid, daysAgo: 0.1, for: mina, label: SolidMetadata.encode(food: "Banana", allergens: []))
        let entries = logbook.entries(for: mina, from: now.addingTimeInterval(-86_400), in: context)
        XCTAssertEqual(TodayLog.lastMeal(among: entries, lastFeed: bottle, isToddler: true), lunch)
        XCTAssertEqual(TodayLog.lastMeal(among: entries, lastFeed: bottle, isToddler: false), bottle, "the alarm and the next feed go by her milk")
        XCTAssertEqual(TodayLog.lastMeal(among: entries, lastFeed: nil, isToddler: true), lunch)
        let later = try log(.nursing, daysAgo: 0.05, for: mina)
        XCTAssertEqual(TodayLog.lastMeal(among: [later] + entries, lastFeed: later, isToddler: true), later)
        XCTAssertNil(TodayLog.lastMeal(among: [], lastFeed: nil, isToddler: true))
    }

    func testAfterAFewDaysWithoutLoggingItIsNoMilkOfLastWinter() throws {
        let mina = try baby(months: 30)
        XCTAssertEqual(facts(mina).noFeedTitle, "Nothing logged yet")
        try log(.nursing, daysAgo: 150, for: mina)
        try log(.sleep, daysAgo: 3.2, for: mina)
        XCTAssertEqual(facts(mina).noFeedTitle, "Last logged 3 days ago", "nobody writes down what she eats")
        try log(.solid, daysAgo: 4.2, for: mina)
        XCTAssertEqual(facts(mina).noFeedTitle, "Last meal logged 4 days ago")
        try log(.bottle, daysAgo: 2.2, for: mina)
        XCTAssertEqual(facts(mina).noFeedTitle, "Last feed logged 2 days ago")
        let ada = try baby(months: 8)
        try log(.nursing, daysAgo: 30, for: ada)
        try log(.solid, daysAgo: 3, for: ada)
        XCTAssertTrue(facts(ada).noFeedTitle.hasPrefix("Last feed logged"), "milk is most of what she eats")
    }

    // MARK: Goals

    /// "None logged yet · 11h goal", every day of a child whose naps nobody times.
    func testNoSleepIsAskedOfAToddlerNobodyTimes() throws {
        func sleep(months: Int, daysAgo: Double?, custom: [Goal.Kind: Double] = [:]) throws -> Bool {
            let baby = try baby(months: months)
            if let daysAgo { try log(.sleep, daysAgo: daysAgo, for: baby) }
            let facts = facts(baby), summary = DaySummary(entries: [], day: now, now: now)
            let goals = facts.goals(for: summary, lastFeed: nil, custom: custom)
            XCTAssertTrue(goals.contains { $0.kind == .sleep })
            return TodayLog.shown(goals, for: summary, custom: custom, layout: facts.layout).contains { $0.kind == .sleep }
        }
        XCTAssertFalse(try sleep(months: 14, daysAgo: nil))
        XCTAssertFalse(try sleep(months: 30, daysAgo: 29))
        XCTAssertTrue(try sleep(months: 30, daysAgo: 20))
        XCTAssertTrue(try sleep(months: 8, daysAgo: nil))
        XCTAssertTrue(try sleep(months: 14, daysAgo: nil, custom: [.sleep: 12]), "a number of their own")
    }

    // MARK: Nights that are over

    /// "Alerts go to both phones" and "I'm on" stood there until she was three.
    func testWhoIsOnGoesWithTheLastShift() throws {
        let mina = try baby(months: 14), day = 86_400.0
        func isOver(_ isToddler: Bool = true, rings: Bool = false, days: Double = 0) -> Bool { TodayLog.areShiftsOver(isToddler: isToddler, rings: rings, now: now.addingTimeInterval(days * day)) }
        XCTAssertTrue(isOver(), "they never took turns")
        XCTAssertFalse(isOver(false), "a baby's parents still may")
        XCTAssertFalse(isOver(rings: true), "the alarm is on for her")

        Prefs.defaults.set(true, forKey: ShiftAlarmGap.hadShiftsKey)
        XCTAssertFalse(isOver(), "from before Mina knew when")
        TodayLog.noteShift(isSomebodyOn: false, now: now)
        XCTAssertFalse(isOver(days: 27))
        XCTAssertTrue(isOver(days: 29))
        TodayLog.noteShift(isSomebodyOn: true, now: now.addingTimeInterval(20 * day))
        TodayLog.noteShift(isSomebodyOn: false, now: now.addingTimeInterval(40 * day))
        XCTAssertFalse(isOver(days: 47))
        XCTAssertTrue(isOver(days: 49))

        XCTAssertTrue(TodayLog.showsWhoIsOn(for: mina, entries: [], isShared: true))
        XCTAssertFalse(TodayLog.showsWhoIsOn(for: mina, entries: [], isShared: true, isOver: true))
        mina.onDutyDeviceID = "other phone"
        XCTAssertTrue(TodayLog.showsWhoIsOn(for: mina, entries: [], isShared: true, isOver: true), "or nobody could take over")
        mina.onDutyDeviceID = nil
        mina.shiftsJSON = String(data: try JSONEncoder().encode([ShiftBlock(name: "Sam", startMinute: 0, endMinute: 300)]), encoding: .utf8)
        XCTAssertTrue(TodayLog.showsWhoIsOn(for: mina, entries: [], isShared: false, isOver: true))
    }
}
