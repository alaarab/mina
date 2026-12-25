import CoreData
import XCTest
@testable import Mina

/// The family flies from London with both phones, one to nine hours east or west. What
/// each screen makes of the log then: nothing about her may change but the time of day.
final class AfterAFlightTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let keys = [Prefs.nameKey, FeedAlarm.onKey, FeedAlarm.gapKey]
    private let zone = NSTimeZone.default
    private let london = AfterAFlightTests.calendar("Europe/London"), newYork = AfterAFlightTests.calendar("America/New_York")
    /// London is an hour ahead of UTC then.
    private let hoursEast = Array(-9 ... -1) + Array(1...9)

    override func setUpWithError() throws {
        for key in keys { Prefs.defaults.removeObject(forKey: key) }
        Prefs.defaults.set("Sam", forKey: Prefs.nameKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
        baby.birthDate = ChildAge.birthday(picked: at(-95, 0), now: at(0, 0), calendar: london)
    }

    override func tearDown() {
        NSTimeZone.default = zone
        for key in keys { Prefs.defaults.removeObject(forKey: key) }
        (baby, logbook) = (nil, nil)
    }

    private static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }
    private func there(_ hours: Int) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: (1 + hours) * 3600)!
        return calendar
    }
    /// Day 0 is June 10.
    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0, by calendar: Calendar? = nil) -> Date {
        (calendar ?? london).date(from: DateComponents(year: 2026, month: 6, day: 10 + day, hour: hour, minute: minute))!
    }
    @discardableResult
    private func log(_ kind: EntryKind, _ date: Date, _ change: (inout EntryDraft) -> Void = { _ in }) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: date)
        change(&draft)
        return try logbook.add(draft, to: baby, in: context)
    }
    /// A bottle every three hours and a nap after it, for two weeks up to `end`.
    private func twoWeeks(until end: Date) throws {
        for back in 0..<112 {
            let fed = end.addingTimeInterval(Double(-3 * back) * 3600)
            try log(.bottle, fed) { $0.amountML = 120 }
            try log(.diaper, fed.addingTimeInterval(-600)) { $0.diaper = .wet }
            try log(.sleep, fed.addingTimeInterval(-7200)) { $0.endedAt = fed.addingTimeInterval(-1200) }
        }
    }
    private var entries: [LogEntry] { (try? context.fetch(LogEntry.request()))?.sorted { $0.startedAt! > $1.startedAt! } ?? [] }

    func testNoDayHasFifteenOrThirtyThreeHours() throws {
        let landed = at(0, 14, 10)
        try twoWeeks(until: at(0, 13))
        let all = entries
        func inAll(_ days: [DayStat]) -> (feeds: Int, wet: Int, milk: Double, sleep: Int) {
            (days.map(\.summary.feeds).reduce(0, +), days.map(\.summary.wet).reduce(0, +), days.map(\.summary.bottleML).reduce(0, +), Int(days.map(\.summary.sleepSeconds).reduce(0, +)))
        }
        let home = inAll(TrendMath.stats(entries: all, days: 17, now: landed, calendar: london))
        XCTAssertEqual(home.feeds, 112)
        for hours in hoursEast {
            let here = there(hours), days = TrendMath.stats(entries: all, days: 17, now: landed, calendar: here)
            XCTAssertTrue(inAll(days) == home, "Trends, \(hours) hours: \(inAll(days)) and not \(home)")
            // A steady eater has eight a day on every one that is over, the day of the flight too.
            XCTAssertEqual(Set(days.filter(\.isFull).map(\.summary.feeds)), [8], "\(hours) hours")
            // Today is from midnight on the clock on the wall.
            let hour = here.component(.hour, from: landed), today = DaySummary(entries: all, day: landed, now: landed, calendar: here)
            XCTAssertEqual(today.feeds, all.filter { $0.kind == .bottle && $0.startedAt! >= here.startOfDay(for: landed) }.count)
            XCTAssertLessThanOrEqual(abs(today.feeds - hour / 3), 1, "\(hours) hours, at \(hour)")
            // Calendar and Today's list have each entry once.
            XCTAssertEqual(DayGrouping.byDay(all, calendar: here).values.map(\.count).reduce(0, +), all.count)
            for (day, dayEntries, _) in TodayLog.days(all, now: landed, calendar: here) {
                XCTAssertTrue(dayEntries.allSatisfy { here.isDate($0.startedAt!, inSameDayAs: day) })
            }
        }
    }

    /// With eight feeds as the goal she isn't behind at any hour in any zone.
    func testTheGoalsAreFairAfterLanding() throws {
        try twoWeeks(until: at(1, 12))
        let all = entries, stage = baby.guideStage(on: at(0, 14), calendar: london)
        for hours in hoursEast {
            for hour in 0..<24 {
                let now = at(0, hour, 20), here = there(hours), past = all.filter { $0.startedAt! <= now }
                let goals = Goals.evaluate(summary: DaySummary(entries: past, day: now, now: now, calendar: here), lastFeed: past.first { $0.kind == .bottle }?.startedAt, stage: stage,
                                           ageDays: 95, custom: [.feeds: 8, .volume: 960, .wet: 8], unit: .milliliters, now: now, calendar: here)
                for goal in goals where [.feeds, .volume, .wet].contains(goal.kind) && here.component(.hour, from: now) < 21 {
                    XCTAssertTrue([.onTrack, .done].contains(goal.status), "\(goal.title), \(goal.detail), \(hours) hours, at \(here.component(.hour, from: now))")
                }
            }
        }
    }

    /// Nothing about when she is due goes by a clock on the wall.
    func testTheAlarmAndAgoStay() throws {
        try twoWeeks(until: at(0, 13))
        let now = at(0, 14, 10), feed = at(0, 13)
        FeedAlarm.isOn = true
        FeedAlarm.gapMinutes = 180
        for hours in [0] + hoursEast {
            NSTimeZone.default = there(hours).timeZone
            let outlook = try XCTUnwrap(FeedAlerts.outlook(logbook: logbook, in: context, now: now))
            XCTAssertEqual(outlook.alarm.due, feed.addingTimeInterval(3 * 3600), "\(hours) hours")
            XCTAssertEqual(outlook.reminder?.expectedAt, feed.addingTimeInterval(3 * 3600), "\(hours) hours")
            XCTAssertEqual(Format.ago(from: feed, to: now), "1h 10m ago")
        }
    }

    /// The bottle of 11 PM in New York is one of 4 AM in London: one feed, and the same moment.
    func testTheBottleOfElevenPM() throws {
        let bottle = try log(.bottle, at(9, 23, by: newYork)) { $0.amountML = 120 }
        XCTAssertEqual(bottle.startedAt, at(10, 4))
        XCTAssertEqual(DayGrouping.byDay([bottle], calendar: newYork).keys.first, at(9, 0, by: newYork))
        XCTAssertEqual(DayGrouping.byDay([bottle], calendar: london).keys.first, at(10, 0))
        func time(_ zone: TimeZone) throws -> String {
            let text = try XCTUnwrap(String(data: Backup.csvData(baby: baby, in: context, timeZone: zone), encoding: .utf8))
            return text.components(separatedBy: "\r\n")[1].components(separatedBy: ",")[4]
        }
        // Read by a doctor or a spreadsheet, both are one moment: the time zone is with it.
        XCTAssertEqual(try time(newYork.timeZone), "2026-06-19T23:00:00.000-04:00")
        XCTAssertEqual(try time(london.timeZone), "2026-06-20T04:00:00.000+01:00")
    }

    func testHerAgeAndTheVisits() throws {
        let item = try XCTUnwrap(CareSchedule.items.first { $0.months == 4 && $0.kind == .checkup })
        for hours in hoursEast {
            let here = there(hours), birthday = here.dateComponents([.year, .month, .day], from: baby.birthDate!)
            XCTAssertEqual([birthday.month, birthday.day], [3, 7])
            for hour in 0..<24 {
                let now = at(0, hour, 30), age = ChildAge.days(birthDate: baby.birthDate!, on: now, calendar: here)
                XCTAssertEqual(age, 95 + here.component(.day, from: now) - 10, "by the date there")
            }
            let fire = try XCTUnwrap(CareSchedule.reminderDate(for: item, birthDate: baby.birthDate!, now: at(0, 12), calendar: here))
            let parts = here.dateComponents([.month, .day, .hour], from: fire)
            XCTAssertEqual([parts.month, parts.day, parts.hour], [7, 6, 9], "9 AM there, the day before July 7")
        }
    }

    /// One a day by the date there, and the copies there are count by it as well: no flight costs a day.
    func testTheDailyBackup() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), backups = AutoBackup(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        func save(_ now: Date, _ here: Calendar) throws -> Bool {
            try log(.bottle, now.addingTimeInterval(-60)) { $0.amountML = 60 }
            return try backups.save(baby, in: context, now: now, calendar: here) != nil
        }
        XCTAssertTrue(try save(at(0, 0, 30), london))
        XCTAssertFalse(try save(at(0, 23), london))
        XCTAssertTrue(try save(at(1, 8, 30), there(-9)), "late on the 10th, and the last one was of the 9th there")
        XCTAssertTrue(try save(at(1, 9, 30), there(-9)))
        XCTAssertTrue(try save(at(1, 15, 30), there(9)), "the 12th there")
    }
}
