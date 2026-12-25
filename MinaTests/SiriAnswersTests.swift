import CoreData
import XCTest
@testable import Mina

/// What a parent hears: the thing asked for first, true, and short enough to be listened to.
final class SiriAnswersTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current
    private let noon = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_780_000_000))!
    private var units: (String?, String?)

    override func setUp() {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        units = (Prefs.defaults.string(forKey: Prefs.unitKey), Prefs.defaults.string(forKey: Prefs.lastNursingSideKey))
        Prefs.defaults.set(VolumeUnit.ounces.rawValue, forKey: Prefs.unitKey)
        Prefs.lastNursingSide = nil
    }
    override func tearDown() {
        Prefs.defaults.set(units.0, forKey: Prefs.unitKey)
        Prefs.defaults.set(units.1, forKey: Prefs.lastNursingSideKey)
        SpokenStop.remember(at: .distantPast)
        logbook = nil
    }

    private func baby(days: Int, on date: Date? = nil) throws -> Baby {
        try logbook.createBaby(name: "Olivia", birthDate: calendar.date(byAdding: .day, value: -days, to: date ?? noon)!, in: context)
    }
    @discardableResult
    private func log(_ kind: EntryKind, _ start: Date, until end: Date? = nil, ml: Double = 0, diaper: DiaperKind? = nil, side: NursingSide? = nil, words: String = "", phone: String? = nil, to baby: Baby) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: start)
        (draft.endedAt, draft.amountML, draft.diaper, draft.side, draft.label) = (end, ml, diaper, side, words)
        let entry = try logbook.add(draft, to: baby, in: context)
        if let phone { entry.deviceID = phone; try context.save() }
        return entry
    }
    private func ago(_ minutes: Double, from now: Date? = nil) -> Date { (now ?? noon).addingTimeInterval(-minutes * 60) }
    private func status(_ baby: Baby, now: Date? = nil) -> SpokenStatus { SpokenStatus(of: baby, in: context, logbook: logbook, now: now ?? noon) }
    private let oz = VolumeUnit.millilitersPerOunce

    // MARK: When did she last eat

    /// It took 23 seconds, with each number twice: "Today: 1 feed", and "Goals: 1 of 8 feeds" at the end.
    func testTheLastMealThenTheDayWithEachNumberOnce() throws {
        let olivia = try baby(days: 9)
        try log(.bottle, ago(160), ml: 3 * oz, to: olivia)
        try log(.diaper, ago(300), diaper: .both, to: olivia)
        try log(.sleep, ago(400), until: ago(200), to: olivia)
        XCTAssertEqual(status(olivia).lastMealAndToday, "Olivia last ate 2 hours 40 minutes ago, 3 oz at \(Format.time(ago(160))). Last poop 5 hours ago. "
            + "Today: 1 of 8 feeds, 3 of 16 ounces, 1 of 6 wet and 1 of 3 dirty diapers, 3 hours 20 minutes of sleep.")
        XCTAssertEqual(status(olivia).wholeDay, "Today Olivia has had 1 of 8 feeds, 3 of 16 ounces, 3 hours 20 minutes of sleep, 1 of 6 wet and 1 of 3 dirty diapers.")
    }

    func testAnEmptyLogHasNoGoalsReadOut() throws {
        let olivia = try baby(days: 9)
        XCTAssertEqual(status(olivia).lastMealAndToday, "No feeds logged for Olivia yet.")
        XCTAssertEqual(status(olivia).wholeDay, "Nothing logged for Olivia today yet.")
    }

    func testAtNightTheDayBeganAtMidnight() throws {
        let night = calendar.date(bySettingHour: 3, minute: 0, second: 0, of: noon)!, olivia = try baby(days: 9, on: night)
        try log(.bottle, ago(300, from: night), ml: 3 * oz, to: olivia)
        XCTAssertEqual(status(olivia, now: night).lastMealAndToday, "Olivia last ate 5 hours ago, 3 oz at \(Format.time(ago(300, from: night))). Nothing logged since midnight.")
        XCTAssertEqual(status(olivia, now: night).wholeDay, "Nothing logged for Olivia since midnight.")
        try log(.bottle, ago(120, from: night), ml: 3 * oz, to: olivia)
        XCTAssertTrue(status(olivia, now: night).lastMealAndToday.hasSuffix(" Since midnight: 1 feed, 3 oz by bottle, no diapers logged."), "no goals after three hours")
    }

    func testAfterNursingTheSideToStartOn() throws {
        let olivia = try baby(days: 20)
        try log(.nursing, ago(170), until: ago(148), side: .left, to: olivia)
        XCTAssertEqual(Prefs.lastNursingSide, .left)
        XCTAssertTrue(status(olivia).lastMealAndToday.hasPrefix("Olivia last ate 2 hours 50 minutes ago, nursing on the left at \(Format.time(ago(170))). Next side: right. Today:"))
        try log(.bottle, ago(10), ml: 2 * oz, to: olivia)
        XCTAssertFalse(status(olivia).lastMealAndToday.contains("Next side"))
    }

    /// "Mina last ate 14 minutes ago", of a baby at the breast.
    func testWhileSheNurses() throws {
        let olivia = try baby(days: 20), timer = try logbook.startNursing(side: .left, for: olivia, at: ago(14), in: context)
        XCTAssertTrue(status(olivia).lastMealAndToday.hasPrefix("Olivia is nursing now, 14 minutes so far, on the left. "))
        try logbook.switchNursingSide(timer, at: ago(4), in: context)
        XCTAssertTrue(status(olivia).lastMealAndToday.hasPrefix("Olivia is nursing now, 14 minutes so far, on the right. "))
        XCTAssertTrue(status(olivia, now: noon.addingTimeInterval(9 * 3600)).lastMealAndToday.hasPrefix("Olivia last ate 9 hours 14 minutes ago"), "nobody ended it")
    }

    /// An hour after lunch she was said to have last eaten 21 days ago, of the last bottle.
    func testAToddlersLastMealIsHerLunch() throws {
        let olivia = try baby(days: 800)
        try log(.bottle, ago(60 * 24 * 21), ml: 6 * oz, to: olivia)
        try log(.solid, ago(60), words: "Pasta", to: olivia)
        XCTAssertEqual(status(olivia).lastMealAndToday, "Olivia last ate 1 hour ago, at \(Format.time(ago(60))). Today: 1 food entry.")
        XCTAssertEqual(status(olivia).wholeDay, "Today Olivia has had 1 food entry. No sleep was logged.")
        try log(.bottle, ago(20), ml: 6 * oz, to: olivia)
        XCTAssertTrue(status(olivia).lastMealAndToday.hasPrefix("Olivia last ate 20 minutes ago, 6 oz at "))
    }

    func testUnderOneBothAreSaid() throws {
        let olivia = try baby(days: 270)
        try log(.bottle, ago(240), ml: 6 * oz, to: olivia)
        try log(.solid, ago(60), words: "Banana", to: olivia)
        XCTAssertTrue(status(olivia).lastMealAndToday.hasPrefix("Olivia last had milk 4 hours ago, 6 oz at \(Format.time(ago(240))), and solid food 1 hour ago. "))
    }

    func testAPhoneNobodyLogsOnSpeaksOfTheLog() throws {
        let olivia = try baby(days: 270)
        try log(.bottle, ago(60 * 24 * 4), ml: 6 * oz, to: olivia)
        try log(.diaper, ago(60 * 24 * 3), diaper: .dirty, to: olivia)
        XCTAssertEqual(status(olivia).lastMealAndToday, "The last feed in Olivia's log was 4 days ago. Last poop logged 3 days ago. Nothing logged today yet.")
    }

    /// The total was read out as it stood, also with last night's sleep still running at noon.
    func testAVeryLongSleepIsSaidWithTheTotal() throws {
        let olivia = try baby(days: 40)
        try logbook.startSleep(for: olivia, at: ago(60 * 11.5), in: context)
        XCTAssertTrue(status(olivia).wholeDay.contains("One sleep of 11 hours 30 minutes is very long."))
    }
}
