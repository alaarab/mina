import CoreData
import XCTest
@testable import Mina

/// The first days on two phones: the one that started the log, and the one that joined it.
final class FirstWeekTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let keys = [Prefs.lastBottleKey, Prefs.guessedBottleKey, Prefs.unitKey]
    private let now = Date.now
    /// The app's own, which would match the amount in the middle of a test: these say when.
    private let hook = Logbook.anyEntryLogged

    override func setUpWithError() throws {
        Logbook.anyEntryLogged = nil
        keys.forEach { Prefs.defaults.removeObject(forKey: $0) }
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: now, in: context)
    }

    override func tearDown() {
        keys.forEach { Prefs.defaults.removeObject(forKey: $0) }
        (baby, logbook) = (nil, nil)
        Logbook.anyEntryLogged = hook
    }

    @discardableResult
    private func bottle(_ ounces: Double, minutesAgo: Double, on phone: String) throws -> LogEntry {
        var draft = EntryDraft(kind: .bottle)
        draft.amountML = ounces * VolumeUnit.millilitersPerOunce
        draft.startedAt = now.addingTimeInterval(-minutesAgo * 60)
        let entry = try logbook.add(draft, to: baby, in: context)
        entry.deviceID = phone
        return entry
    }

    private var start: String { Prefs.unit.format(ml: Prefs.lastBottleML) }

    /// Kim joined at the hospital. Her widget's button gave a one-day-old 3 oz,
    /// and Today called that the last bottle.
    func testThePhoneThatJoinsStartsAtHerLastBottle() throws {
        FirstBottle.match(baby, in: context, now: now)
        XCTAssertEqual(start, "1.5 oz", "nothing logged yet: the guide's, as on the phone that started the log")
        try bottle(0.5, minutesAgo: 200, on: "sams-phone")
        try bottle(1, minutesAgo: 20, on: "sams-phone")
        Prefs.defaults.removeObject(forKey: Prefs.lastBottleKey)
        FirstBottle.match(baby, in: context, now: now)
        XCTAssertEqual(start, "1 oz")
        try bottle(2, minutesAgo: 5, on: "sams-phone")
        FirstBottle.match(baby, in: context, now: now)
        XCTAssertEqual(start, "2 oz")
    }

    func testOnceABottleIsLoggedHereItIsTheLastAmountOfThisPhone() throws {
        FirstBottle.match(baby, in: context, now: now)
        Prefs.rememberBottle(ml: 1.5 * VolumeUnit.millilitersPerOunce)
        try bottle(1.5, minutesAgo: 60, on: Prefs.deviceID)
        try bottle(3, minutesAgo: 5, on: "sams-phone")
        FirstBottle.match(baby, in: context, now: now)
        XCTAssertEqual(start, "1.5 oz")
    }

    /// Kim typed 8 oz for 1, and Sam put it right. One tap on Kim's widget
    /// logged 8 oz again.
    func testAWrongAmountPutRightIsNotTheNextOne() throws {
        let wrong = try bottle(8, minutesAgo: 60, on: Prefs.deviceID)
        Prefs.rememberBottle(ml: wrong.amountML)
        wrong.amountML = VolumeUnit.millilitersPerOunce
        FirstBottle.match(baby, in: context, now: now)
        XCTAssertEqual(start, "1 oz")

        let twice = try bottle(5, minutesAgo: 5, on: Prefs.deviceID)
        Prefs.rememberBottle(ml: twice.amountML)
        context.delete(twice)
        FirstBottle.match(baby, in: context, now: now)
        XCTAssertEqual(start, "1 oz", "deleted, so the one before")
    }

    func testAnAmountFromBeforeStaysWhileNoBottleOfThisPhoneIsHere() throws {
        Prefs.defaults.set(120.0, forKey: Prefs.lastBottleKey)
        try bottle(1, minutesAgo: 5, on: "sams-phone")
        FirstBottle.match(baby, in: context, now: now)
        XCTAssertEqual(Prefs.lastBottleML, 120)
    }

    /// The page for the 3-to-5-day visit began with three blank days "not
    /// logged", from before she was born.
    func testTheReportBeginsOnTheDaySheWasBorn() throws {
        let calendar = Calendar.current, today = calendar.startOfDay(for: now)
        let birth = calendar.date(byAdding: .day, value: -4, to: today)!
        for day in 0..<5 {
            try bottle(1, minutesAgo: now.timeIntervalSince(calendar.date(byAdding: .day, value: day, to: birth)!) / 60, on: Prefs.deviceID)
        }
        func report(born: Date?) throws -> ReportContent {
            let entries = try context.fetch(LogEntry.request())
            let stats = TrendMath.stats(entries: entries, days: 8, now: now)
            return ReportContent(babyName: "Mina", birthDate: born, age: "", stats: stats, entries: entries, growth: [], milestones: [], unit: .ounces)
        }
        let first = try report(born: birth)
        XCTAssertEqual(first.rows.map { $0[1] }, ["1", "1", "1", "1", "1"])
        XCTAssertTrue(first.period.contains("Log for \(birth.formatted(date: .abbreviated, time: .omitted)) to"), first.period)
        XCTAssertEqual(try report(born: nil).rows.count, 8)
        XCTAssertEqual(try report(born: calendar.date(byAdding: .day, value: -2, to: today)).rows.count, 5, "logged before the birthday that was set: shown, or nobody sees that it is wrong")
    }

    /// Both read "Alarms and alerts go to both phones" and went to sleep. The
    /// alarm and the reminder are off until a parent turns them on.
    func testNobodyOnPromisesOnlyWhatThisPhoneDoes() {
        func says(_ isSupported: Bool, on: Bool = false, blocked: Bool = false, reminders: Bool = false, refused: Bool = false) -> String {
            ShiftAlarmGap.nobodyOn(isSupported: isSupported, isOn: on, isBlocked: blocked, remindersOn: reminders, isRefused: refused)
        }
        XCTAssertEqual(says(true, on: true), "Alarms and alerts go to both phones")
        XCTAssertEqual(says(true, reminders: true), "Reminders and alerts go to both phones")
        XCTAssertEqual(says(false, reminders: true), "Reminders and alerts go to both phones")
        // That nothing rings here is said once, by the row about this phone's alarm.
        for silent in [says(true), says(false), says(true, on: true, blocked: true), says(false, reminders: true, refused: true), says(false, on: true)] {
            XCTAssertEqual(silent, "Alerts go to both phones")
        }
    }

    /// "Nobody's on" and two lines under it, every day, in a log whose parents have never
    /// had a shift. One line beside "I'm on" is enough to find out that there are some.
    func testBeforeTheFirstShiftOneLineSaysWhoRings() {
        func says(on: Bool = false, blocked: Bool = false, reminders: Bool = false, isForHer: Bool = true, isQuiet: Bool = false, many: Bool = false) -> String {
            ShiftAlarmGap.beforeAnyShift(isSupported: true, isOn: on, isBlocked: blocked, remindersOn: reminders, isRefused: false, isForHer: isForHer, isQuiet: isQuiet, hasManyPhones: many)
        }
        XCTAssertEqual(says(on: true), "Alarms go to both phones")
        XCTAssertEqual(says(on: true, many: true), "Alarms go to every phone")
        XCTAssertEqual(says(reminders: true), "Reminders go to both phones")
        XCTAssertEqual(says(on: true, isQuiet: true), "Only the other phone can ring, if its alarm is on and it isn't quiet too")
        XCTAssertEqual(says(on: true, isQuiet: true, many: true), "Only the other phones can ring, if their alarms are on and they aren't quiet too")
        // No phone is said to ring that doesn't: "Both phones ring" can be true of neither.
        for silent in [says(), says(on: true, blocked: true), says(on: true, isForHer: false)] { XCTAssertEqual(silent, "Alerts go to both phones") }
    }
}
