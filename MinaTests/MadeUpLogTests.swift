import CoreData
import XCTest
@testable import Mina

/// The numbers a tired parent acts on, over logs made up from a seed: twins, two
/// phones, timers left open, clock changes, entries logged late or put right,
/// and babies from the day they're born to three years. The same logs on every
/// run, so "log 17" in a failure can be found again.
final class MadeUpLogTests: XCTestCase {
    private var savedTargets: [Goal.Kind: Double] = [:]

    override func setUp() {
        savedTargets = Goals.custom()
        Goals.setCustom([:])
    }

    override func tearDown() { Goals.setCustom(savedTargets) }

    func testTheNumbersHoldInEveryMadeUpLog() throws {
        for number in 0..<40 {
            let log = try MadeUpLog(number: number)
            for (index, baby) in log.babies.enumerated() {
                let name = "log \(number), \(baby.displayName), \(log.calendar.timeZone.identifier), \(log.now)"
                let history = try log.history(of: baby), stats = log.stats(of: baby)
                try checkADayIsTheSumOfItsRows(log, history, stats, written: log.written[index], name)
                try checkNoSleepIsCountedTwice(log, history, stats, name)
                try checkEveryScreenAgrees(log, baby, history, stats, name)
                try checkTheNextFeed(log, baby, lastFed: log.written[index].filter { $0.kind.isFeed }.map(\.startedAt).max(), name)
                try checkAWetDiaperOnlyHelps(log, baby, name)
            }
        }
    }

    // MARK: Totals

    /// Counted from what was written, day by day, not from what the store gives back.
    private func checkADayIsTheSumOfItsRows(_ log: MadeUpLog, _ history: [LogEntry], _ stats: [DayStat], written: [EntryDraft], _ name: String) throws {
        XCTAssertEqual(history.count, written.count, "\(name): the other twin's stay out")
        let sections = DayGrouping.dayRuns(history, calendar: log.calendar)
        for stat in stats {
            let day = try XCTUnwrap(log.calendar.dateInterval(of: .day, for: stat.day))
            func on(_ date: Date?) -> Bool { date.map { $0 >= day.start && $0 < day.end } ?? false }
            let drafts = written.filter { on($0.startedAt) }, summary = stat.summary, name = "\(name), on \(stat.day)"
            let rows = sections.filter { $0.day == day.start }.flatMap { history[$0.range] }
            XCTAssertEqual(rows.count, drafts.count, name)
            XCTAssertEqual(summary.feeds, drafts.filter { $0.kind.isFeed }.count, name)
            XCTAssertEqual(summary.bottleML, drafts.filter { $0.kind == .bottle }.reduce(0) { $0 + $1.amountML }, accuracy: 0.001, name)
            XCTAssertEqual(summary.foods, drafts.filter { $0.kind == .solid }.count, name)
            XCTAssertEqual(summary.diapers, drafts.filter { $0.kind == .diaper }.count, name)
            XCTAssertEqual(summary.wet, drafts.filter { $0.diaper == .wet || $0.diaper == .both }.count, name)
            XCTAssertEqual(summary.dirty, drafts.filter { $0.diaper == .dirty || $0.diaper == .both }.count, name)
            XCTAssertEqual(summary.nursingSeconds, rows.filter { $0.kind == .nursing }.reduce(0) { $0 + ($1.duration(now: log.now) ?? 0) }, accuracy: 0.001, name)
        }
    }

    /// Every minute she was asleep by some row in History, once, on the day it
    /// fell in. So the rows' lengths don't add up to the total, on purpose: a nap
    /// both phones timed is one nap, and a night is part of two days. Nursing
    /// timed on both phones does count twice, until Today asks and is told.
    private func checkNoSleepIsCountedTwice(_ log: MadeUpLog, _ history: [LogEntry], _ stats: [DayStat], _ name: String) throws {
        let first = log.now.addingTimeInterval(-30 * 86_400)
        func minute(_ date: Date) -> Int { max(0, Int((date.timeIntervalSince(first) / 60).rounded())) }
        var asleep = [Bool](repeating: false, count: minute(log.now))
        for row in history where row.kind == .sleep {
            let from = try XCTUnwrap(row.startedAt), to = min(log.now, from.addingTimeInterval(row.duration(now: log.now) ?? 0))
            if to > from { for index in minute(from)..<minute(to) { asleep[index] = true } }
        }
        for stat in stats {
            let day = try XCTUnwrap(log.calendar.dateInterval(of: .day, for: stat.day))
            let minutes = asleep[min(asleep.count, minute(day.start))..<min(asleep.count, minute(day.end))].filter { $0 }.count
            XCTAssertEqual(stat.summary.sleepSeconds, Double(minutes) * 60, accuracy: 0.001, "\(name), on \(stat.day)")
        }
    }

    // MARK: One day, many screens

    private func checkEveryScreenAgrees(_ log: MadeUpLog, _ baby: Baby, _ history: [LogEntry], _ stats: [DayStat], _ name: String) throws {
        let now = log.now, calendar = log.calendar
        let today = try XCTUnwrap(stats.last), yesterday = stats[stats.count - 2]

        // Today: the tiles and the two days under them, from its own fetch.
        let fetched = try log.context.fetch(TodayLog.request(for: baby, now: now, calendar: calendar))
        let tiles = DaySummary(entries: fetched, day: now, now: now, calendar: calendar)
        XCTAssertEqual(numbers(tiles), numbers(today.summary), "Today, \(name)")
        for section in TodayLog.days(fetched, now: now, calendar: calendar) {
            XCTAssertEqual(numbers(section.summary), numbers(section.day == today.day ? today.summary : yesterday.summary), "\(section.day) on Today, \(name)")
        }

        // Calendar, from the month's entries sorted into days.
        let byDay = DayGrouping.byDay(history, calendar: calendar)
        for stat in stats {
            XCTAssertEqual(numbers(MonthGrid.totals(of: stat.day, byDay: byDay, now: now, calendar: calendar)), numbers(stat.summary), "\(stat.day) in Calendar, \(name)")
        }

        // The widgets and Siri read from yesterday's start. Where clocks change
        // at midnight they miss an hour of it, on the one day a year that starts
        // at 1 AM; that is theirs to fix, and changes no total.
        let from = calendar.startOfDay(for: try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now))))
        let widget = DaySummary(entries: log.logbook.entries(for: baby, from: from, in: log.context), day: now, now: now, calendar: calendar)
        XCTAssertEqual(numbers(widget), numbers(today.summary), "the widgets, \(name)")
        XCTAssertEqual(widget.coveredFrom, tiles.coveredFrom, "the widgets' goals, \(name)")

        // The digest covers the same seven days Trends averages. They can differ
        // on whether a day was logged in full, but only on the first one back
        // after a gap of a week, as Trends looks two weeks back and the digest a
        // day more. No log here has such a gap.
        let week = Array(stats.dropLast().suffix(7)), average = DayAverages(week)
        let digest = try XCTUnwrap(WeeklyDigest.weeks(until: now, in: log.context, logbook: log.logbook, now: now, calendar: calendar).first { $0.name == baby.displayName }?.this)
        XCTAssertEqual(digest.feeds, week.reduce(0) { $0 + $1.summary.feeds }, name)
        XCTAssertEqual(digest.wet, week.reduce(0) { $0 + $1.summary.wet }, name)
        XCTAssertEqual(digest.dirty, week.reduce(0) { $0 + $1.summary.dirty }, name)
        XCTAssertEqual(digest.foods, week.reduce(0) { $0 + $1.summary.foods }, name)
        // A night belongs whole to the evening it began, so this can be longer
        // than all the sleep in that day's total.
        XCTAssertEqual(digest.longestSleep, week.map(\.longestSleep).max() ?? 0, name)
        XCTAssertEqual(digest.nights, average.days, name)
        XCTAssertEqual(digest.bottleMLPerDay, average.bottleML, accuracy: 0.001, name)
        XCTAssertEqual(digest.sleepPerDay, average.sleepSeconds, accuracy: 0.001, name)

        // The report's last row is today so far.
        let report = ReportContent(babyName: baby.displayName, birthDate: baby.birthDate, age: "", stats: Array(stats.suffix(8)), entries: fetched,
                                   growth: [], milestones: [], unit: .milliliters, calendar: calendar)
        let row = try XCTUnwrap(report.rows.last)
        if tiles.feeds + tiles.foods + tiles.diapers > 0 || tiles.sleepSeconds > 0 {
            XCTAssertEqual([row[1], row[2], row[5], row[6]], ["\(tiles.feeds)", "\(tiles.foods)", "\(tiles.wet)", "\(tiles.dirty)"], name)
            XCTAssertEqual(row[7], tiles.sleepSeconds > 0 ? Format.duration(tiles.sleepSeconds) : "–", name)
        }
        XCTAssertEqual(report.average?[1], average.days > 0 ? String(format: "%.1f", average.feeds) : nil, name)

        // Ask has no calendar to pass, so only where the phone is.
        guard calendar.timeZone == Calendar.current.timeZone else { return }
        let ask = AskContext.build(babyName: baby.displayName, birthDate: baby.birthDate,
                                   entries: log.logbook.entries(for: baby, from: AskContext.start(now: now), in: log.context), unit: .milliliters, now: now)
        guard !ask.contains("Nothing has been logged in the last") else {
            return XCTAssertEqual(numbers(tiles).reduce(0, +), 0, name)
        }
        let line = try XCTUnwrap(ask.components(separatedBy: "\n").first { $0.hasPrefix("Today so far") })
        if tiles.feeds > 0 { XCTAssertTrue(line.contains(": \(Format.count(tiles.feeds, "milk feed")),"), "\(line), \(name)") }
        if tiles.diapers > 0 { XCTAssertTrue(line.contains("(\(tiles.wet) wet, \(tiles.dirty) dirty)"), "\(line), \(name)") }
        if tiles.sleepSeconds > 0 { XCTAssertTrue(line.contains("slept \(Format.duration(tiles.sleepSeconds))"), "\(line), \(name)") }
        let typical = try XCTUnwrap(ask.components(separatedBy: "\n").first { $0.hasPrefix("This week") })
        XCTAssertTrue(typical.contains(average.days > 0 ? "from \(Format.count(average.days, "fully logged day"))" : "no fully logged day"), "\(typical), \(name)")
    }

    private func numbers(_ day: DaySummary) -> [Double] {
        [Double(day.feeds), day.bottleML, day.nursingSeconds, Double(day.foods), Double(day.diapers), Double(day.wet), Double(day.dirty), day.sleepSeconds, Double(day.sleeps)]
    }

    // MARK: The next feed

    private func checkTheNextFeed(_ log: MadeUpLog, _ baby: Baby, lastFed: Date?, _ name: String) throws {
        let now = log.now
        let shown = TodayLog.nextFeed(for: baby, now: now, logbook: log.logbook, in: log.context)
        let reminder = try XCTUnwrap(FeedAlerts.outlook(logbook: log.logbook, in: log.context, for: baby, now: now)).reminder
        XCTAssertEqual(shown, reminder, "Today and the reminder, \(name)")
        let ask = AskContext.build(babyName: "", birthDate: baby.birthDate, entries: log.logbook.entries(for: baby, from: AskContext.start(now: now), in: log.context), unit: .ounces, now: now)
        XCTAssertEqual(ask.components(separatedBy: "\n").first { $0.hasPrefix("Mina's estimate of the next feed") }?.components(separatedBy: "going by ").last, shown.map { $0.basis + "." }, name)
        guard let shown else { return }
        XCTAssertEqual(shown.expectedAt.timeIntervalSince(try XCTUnwrap(lastFed)), shown.interval, accuracy: 0.001, name)
        XCTAssertTrue((20 * 60...6 * 3600).contains(shown.interval), "\(shown.interval / 3600) h, \(name)")
        XCTAssertLessThan(now, shown.expectedAt.addingTimeInterval(shown.interval), "spent, \(name)")
    }

    // MARK: Goals

    private func checkAWetDiaperOnlyHelps(_ log: MadeUpLog, _ baby: Baby, _ name: String) throws {
        let now = log.now, calendar = log.calendar, age = baby.ageDays(on: now, calendar: calendar)
        func goals() throws -> (goals: [Goal], coveredFrom: Date?) {
            let fetched = try log.context.fetch(TodayLog.request(for: baby, now: now, calendar: calendar))
            let summary = DaySummary(entries: fetched, day: now, now: now, calendar: calendar)
            return (Goals.evaluate(summary: summary, lastFeed: fetched.first { $0.kind.isFeed }?.startedAt, stage: baby.guideStage(on: now, calendar: calendar), ageDays: age,
                                   weightGrams: 4000, unit: .ounces, now: now, calendar: calendar), summary.coveredFrom)
        }
        func rank(_ status: Goal.Status) -> Int { [.short, .behind, .onTrack, .done].firstIndex(of: status)! }
        let before = try goals()
        for goal in before.goals {
            XCTAssertTrue((0...1).contains(goal.progress), "\(goal), \(name)")
            XCTAssertGreaterThanOrEqual(goal.value, 0, "\(goal), \(name)")
        }
        if let worry = Goals.concern(before.goals, ageDays: age) {
            let short = before.goals.filter { $0.status == .short }.map(\.kind)
            XCTAssertTrue(short.contains(.wet) || short.contains(.feedGap), "\(worry) \(name)")
            XCTAssertLessThan(try XCTUnwrap(age), 183, "\(worry) \(name)")
        }
        // Written down late, for the first moment the log covers today. Any
        // earlier and it can make a goal worse, on purpose: on the day Mina was
        // installed only the hours since the first entry are judged, and this
        // one says there were more. A nap can too: with none, nobody timed her.
        var diaper = EntryDraft(kind: .diaper, startedAt: before.coveredFrom ?? calendar.startOfDay(for: now))
        diaper.diaper = .wet
        try log.logbook.add(diaper, to: baby, in: log.context, save: false)
        let after = try goals()
        for (was, isNow) in zip(before.goals, after.goals) {
            XCTAssertGreaterThanOrEqual(rank(isNow.status), rank(was.status), "\(was.detail) became \(isNow.detail), \(name)")
        }
        if Goals.concern(before.goals, ageDays: age) == nil { XCTAssertNil(Goals.concern(after.goals, ageDays: age), name) }
    }
}

// MARK: Making one up

/// Two and a half weeks at most, written the way a family writes it.
private struct MadeUpLog {
    let calendar: Calendar, now: Date
    let logbook: Logbook
    private(set) var babies: [Baby] = []
    /// What was logged for each baby, as last corrected.
    private(set) var written: [[EntryDraft]] = []

    var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    init(number: Int) throws {
        var dice = Dice(seed: UInt64(number))
        // The phone's own zone, one whose clocks change at 2 AM, two where they change at midnight.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = [Calendar.current.timeZone, TimeZone(identifier: "America/Los_Angeles")!, TimeZone(identifier: "America/Santiago")!, TimeZone(identifier: "Asia/Beirut")!][number % 4]
        self.calendar = calendar
        let some = Date(timeIntervalSince1970: 1_767_225_600 + Double(dice.roll(0...300)) * 86_400)
        let change = calendar.timeZone.nextDaylightSavingTimeTransition(after: some)
        now = (change ?? some).addingTimeInterval(Double(dice.roll(-600...4500)) * 60)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        let age = dice.pick([0, 0, 1, 2, 4, 6, 10, 13, 20, 27, 40, 70, 100, 150, 182, 183, 250, 300, 400, 600, 800, 1095])
        let birth = calendar.date(byAdding: .day, value: -age, to: calendar.startOfDay(for: now))!
        let daysLogged = dice.pick([0, 1, 2, 5, 9, 17, 17, 17])
        for name in number % 3 == 0 ? ["Mina", "Olivia"] : ["Mina"] {
            let baby = try logbook.createBaby(name: name, birthDate: birth, in: context)
            babies.append(baby)
            written.append([])
            var at = max(birth, now.addingTimeInterval(-Double(daysLogged) * 86_400 - Double(dice.roll(0...700)) * 60))
            while at < now { at = try live(from: at, age: age, baby: babies.count - 1, &dice) }
            try putRight(babies.count - 1, &dice)
        }
        try context.save()
    }

    /// She wakes, eats, is changed, and sleeps again. Returns when she wakes next.
    private mutating func live(from woke: Date, age: Int, baby: Int, _ dice: inout Dice) throws -> Date {
        // A day away from the phone.
        if dice.isLucky(1, in: 60) { return woke.addingTimeInterval(Double(dice.roll(600...2400)) * 60) }
        func after(_ minutes: Int) -> Date { woke.addingTimeInterval(Double(minutes) * 60) }
        let hour = calendar.component(.hour, from: woke), isNight = hour >= 19 || hour < 5
        let awake = age < 60 ? dice.roll(30...90) : age < 200 ? dice.roll(80...150) : dice.roll(150...330)
        let asleep = isNight ? (age < 60 ? dice.roll(60...260) : dice.roll(240...660)) : dice.roll(20...(age < 60 ? 200 : 130))

        for _ in 0..<(dice.isLucky(1, in: 8) ? 2 : 1) {
            var feed = EntryDraft(kind: dice.isLucky(1, in: 2) ? .bottle : .nursing, startedAt: after(dice.roll(0...25)))
            if feed.kind == .bottle {
                feed.amountML = Double(dice.roll(2...24)) * 10
            } else {
                feed.side = dice.pick([.left, .right])
                let start = Int(feed.startedAt.timeIntervalSince1970), length = dice.roll(3...45)
                if dice.isLucky(4, in: 5) { feed.label = "left:\(start)" + (dice.isLucky(1, in: 2) ? "|right:\(start + 60 * (length / 2))" : "") }
                feed.endedAt = feed.startedAt.addingTimeInterval(Double(length) * 60)
                // Left running, going right now, or told to Siri on 1.1.1.
                if feed.endedAt! > now || dice.isLucky(1, in: 12) { feed.endedAt = nil }
            }
            try write(feed, baby, &dice)
        }
        if dice.isLucky(4, in: 5) {
            var diaper = EntryDraft(kind: .diaper, startedAt: after(dice.roll(5...awake)))
            diaper.diaper = dice.pick([.wet, .wet, .wet, .dirty, .both])
            try write(diaper, baby, &dice)
        }
        if age > 180, dice.isLucky(3, in: 4) { try write(EntryDraft(kind: .solid, startedAt: after(dice.roll(30...awake))), baby, &dice) }
        if dice.isLucky(1, in: 4) {
            var other = EntryDraft(kind: dice.pick([.tummyTime, .growth, .medicine, .bath, .temperature, .milestone, .stash, .vaccine, .checkup, .note, .pumping]), startedAt: after(dice.roll(5...awake)))
            other.note = "Something to remember"
            if other.kind == .tummyTime { other.endedAt = min(now, other.startedAt.addingTimeInterval(300)) }
            try write(other, baby, &dice)
        }
        if dice.isLucky(9, in: 10) {
            var sleep = EntryDraft(kind: .sleep, startedAt: after(awake))
            sleep.endedAt = after(awake + asleep)
            if after(awake + asleep) > now || dice.isLucky(1, in: 15) { sleep.endedAt = nil }
            try write(sleep, baby, &dice)
            // The other phone timed it too, and may have forgotten about it.
            if dice.isLucky(1, in: 7) {
                sleep.startedAt = max(woke, sleep.startedAt.addingTimeInterval(Double(dice.roll(-12...12)) * 60))
                sleep.endedAt = after(awake + asleep) > now || dice.isLucky(1, in: 3) ? nil : max(sleep.startedAt, after(awake + asleep + dice.roll(-15...15)))
                if let end = sleep.endedAt, end > now { sleep.endedAt = now }
                try write(sleep, baby, &dice)
            }
        }
        return after(awake + asleep)
    }

    private mutating func write(_ draft: EntryDraft, _ baby: Int, _ dice: inout Dice) throws {
        guard draft.startedAt <= now else { return }
        let entry = try logbook.add(draft, to: babies[baby], in: context, save: false)
        entry.endedAt = draft.endedAt       // 1.1.1 left "Mina nursed" open
        if dice.isLucky(1, in: 3) { entry.deviceID = "the other phone" }
        written[baby].append(draft)
        entries.append((entry, baby, written[baby].count - 1))
    }

    private var entries: [(entry: LogEntry, baby: Int, index: Int)] = []

    /// A few times and amounts changed afterwards, and something logged late.
    private mutating func putRight(_ baby: Int, _ dice: inout Dice) throws {
        for (entry, owner, index) in entries where owner == baby && dice.isLucky(1, in: 25) {
            var draft = written[baby][index]
            guard draft.kind != .nursing || draft.label.isEmpty else { continue }
            let moved = Double(dice.roll(-300...300)) * 60
            draft.startedAt = min(now, draft.startedAt.addingTimeInterval(moved))
            draft.endedAt = draft.endedAt.map { min(now, max(draft.startedAt, $0.addingTimeInterval(moved))) }
            if draft.kind == .bottle { draft.amountML += 30 }
            logbook.apply(draft, to: entry)
            written[baby][index] = draft
        }
    }

    // MARK: Read back

    func history(of baby: Baby) throws -> [LogEntry] {
        let request = LogEntry.request()
        request.predicate = HistoryFilter.predicate(baby: baby, filter: .all, query: "")
        return try context.fetch(request)
    }

    /// The fourteen days Trends draws, from what it fetches for them.
    func stats(of baby: Baby) -> [DayStat] {
        let from = calendar.date(byAdding: .day, value: -14, to: calendar.startOfDay(for: now))!
        return TrendMath.stats(entries: logbook.entries(for: baby, from: from, in: context), days: 14, now: now, calendar: calendar)
    }
}

private struct Dice: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &* 0x1234_5678_9ABC_DEF1 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func roll(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &self) }
    mutating func isLucky(_ chances: Int, in outOf: Int) -> Bool { roll(1...outOf) <= chances }
    mutating func pick<T>(_ options: [T]) -> T { options[roll(0...options.count - 1)] }
}
