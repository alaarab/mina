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

    // MARK: Logging

    func testAnAmountIsSaidInTheUnitItWasSaidIn() throws {
        let olivia = try baby(days: 9)
        XCTAssertTrue(try LogBottleIntent.reply(to: .ml10, for: olivia, in: context, logbook: logbook).hasPrefix("Logged a bottle of 10 ml for Olivia at "))
        XCTAssertEqual([FeedAmount.oz4_5, .ml120].map(\.spoken), ["4.5 oz", "120 ml"])
        let kilos = try XCTUnwrap(BabyWeight.allCases.first { $0.rawValue == "kg3_4" }), pounds = try XCTUnwrap(BabyWeight.allCases.first { $0.rawValue == "lb8oz4" })
        let day90 = calendar.date(byAdding: .day, value: 90, to: noon)!
        XCTAssertEqual([kilos, pounds].map { Measure.weight(grams: $0.grams, unit: $0.unit) }, ["3.4 kg", "8 lb 4 oz"])
        XCTAssertTrue(try LogWeightIntent.record(grams: kilos.grams, unit: kilos.unit, for: olivia, in: context, logbook: logbook, now: day90).hasPrefix("Logged 3.4 kg for Olivia."))
    }

    /// Two parents, one bottle: whoever only talks to Siri never saw Today's question.
    func testSaysThatTheOtherParentLoggedItToo() throws {
        let olivia = try baby(days: 40, on: .now), before = ago(2, from: .now)
        try log(.bottle, before, ml: 4 * oz, phone: "theirs", to: olivia)
        let also = " Another phone logged the same at \(Format.time(before)). If that was this one, say “undo the last entry in Mina”."
        XCTAssertTrue(try LogBottleIntent.reply(to: .oz4, for: olivia, in: context, logbook: logbook).hasSuffix(also))
        try log(.diaper, before, diaper: .dirty, phone: "theirs", to: olivia)
        XCTAssertTrue(try LogDiaperIntent.reply(to: .dirty, for: olivia, in: context, logbook: logbook).hasSuffix(also))
        try log(.nursing, before, until: .now, side: .left, phone: "theirs", to: olivia)
        XCTAssertTrue(try LogNursingIntent.reply(side: .left, minutes: 2, for: olivia, in: context, logbook: logbook).hasSuffix(also))
    }

    func testTheUndoneOneIsThisPhones() throws {
        let olivia = try baby(days: 40, on: .now)
        let theirs = try log(.bottle, ago(2, from: .now), ml: 4 * oz, phone: "theirs", to: olivia)
        _ = try LogBottleIntent.reply(to: .oz4, for: olivia, in: context, logbook: logbook)
        XCTAssertNotNil(try logbook.undoLastEntry(for: olivia, in: context))
        XCTAssertEqual(logbook.lastFeed(for: olivia, in: context), theirs)
    }

    func testTwoOfHerOwnOrTwoAmountsAreTwo() throws {
        let olivia = try baby(days: 40, on: .now)
        try log(.bottle, ago(2, from: .now), ml: 4 * oz, to: olivia)
        XCTAssertFalse(try LogBottleIntent.reply(to: .oz4, for: olivia, in: context, logbook: logbook).contains("Another phone"))
        // A wet one after a dirty one, or 4 oz after 2.
        try log(.diaper, ago(2, from: .now), diaper: .dirty, phone: "theirs", to: olivia)
        XCTAssertFalse(try LogDiaperIntent.reply(to: .wet, for: olivia, in: context, logbook: logbook).contains("Another phone"))
        let ben = try logbook.createBaby(name: "Ben", birthDate: .now, in: context)
        try log(.bottle, ago(2, from: .now), ml: 2 * oz, phone: "theirs", to: ben)
        XCTAssertFalse(try LogBottleIntent.reply(to: .oz4, for: ben, in: context, logbook: logbook).contains("Another phone"))
    }

    // MARK: Sleep

    func testTheOtherParentWasQuickerToWakeHer() throws {
        let olivia = try baby(days: 40)
        try log(.sleep, ago(90), until: ago(2), phone: "theirs", to: olivia)
        XCTAssertEqual(try EndSleepIntent.wake(olivia, in: context, logbook: logbook, now: noon), "Olivia's sleep already ended at \(Format.time(ago(2))), after 1 hour 28 minutes.")
        XCTAssertEqual(try EndSleepIntent.wake(olivia, in: context, logbook: logbook, now: noon.addingTimeInterval(3600)), "Olivia wasn't marked as asleep, so nothing was saved. You can add the sleep in Mina.")
    }

    /// The nap went nowhere, and "already asleep for 15 hours" didn't say so.
    func testANapWhileLastNightsSleepStillRuns() throws {
        let olivia = try baby(days: 40)
        try logbook.startSleep(for: olivia, at: ago(15.5 * 60), in: context)
        XCTAssertEqual(try StartSleepIntent.fallAsleep(olivia, in: context, logbook: logbook, now: noon),
                       "No new sleep started. Olivia is still marked as asleep since yesterday at \(Format.time(ago(15.5 * 60))). Open Mina to set when she woke.")
        _ = try EndSleepIntent.wake(olivia, in: context, logbook: logbook, now: noon)
        XCTAssertEqual(try StartSleepIntent.fallAsleep(olivia, in: context, logbook: logbook, now: noon.addingTimeInterval(60)), "Olivia's sleep started at \(Format.time(noon.addingTimeInterval(60))).")
        XCTAssertEqual(try StartSleepIntent.fallAsleep(olivia, in: context, logbook: logbook, now: noon.addingTimeInterval(180)), "Olivia has already been asleep for 2 minutes.")
    }

    // MARK: Undo

    /// "Removed Bottle · 4 oz for Olivia."
    func testUndoSaysWhatItWasInWords() throws {
        let olivia = try baby(days: 40)
        func removed(_ kind: EntryKind, ml: Double = 0, diaper: DiaperKind? = nil, side: NursingSide? = nil) throws -> String {
            UndoLastEntryIntent.removed(EntrySnapshot(entry: try log(kind, noon, until: kind == .nursing ? noon : nil, ml: ml, diaper: diaper, side: side, to: olivia)))
        }
        XCTAssertEqual(try removed(.bottle, ml: 4 * oz), "Removed the 4 oz bottle for Olivia.")
        XCTAssertEqual(try removed(.bottle), "Removed the bottle for Olivia.")
        XCTAssertEqual(try removed(.nursing, side: .both), "Removed the nursing on both sides for Olivia.")
        XCTAssertEqual(try removed(.diaper, diaper: .both), "Removed the wet and dirty diaper for Olivia.")
        XCTAssertEqual(try removed(.pumping, ml: 5 * oz, side: .both), "Removed the 5 oz pumped for Olivia.")
        XCTAssertEqual(try removed(.growth), "Removed the measurement for Olivia.")
    }
}
