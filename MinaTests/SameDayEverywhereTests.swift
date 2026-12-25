import CoreData
import XCTest
@testable import Mina

/// Does Mina ever say two things about the same day? Hundreds of logs made up
/// from a seed, each asked for in every place that sums one up, and held against
/// the entries as they were written, added up here without the app's own sums.
///
/// `MadeUpLogTests` does it for the totals. This is about what is said with them,
/// and has what those logs don't: a feed or a nap a few minutes ahead of this
/// phone's clock, a feed both parents logged, a sleep inside a sleep, an empty
/// bottle, her first half day, a birthday put right and both units.
///
/// The app's views and the widgets can't be asked from here, so for those it is
/// the numbers they are given.
///
/// These differ on purpose, so they are no reason to change a screen:
/// - Today isn't over. It is left out of every average and out of the digest. Trends' tile and
///   Ask have its longest sleep, the digest has only that of the seven days before.
/// - The digest counts what was logged on all seven days. Its amounts a day, as in Trends, Ask
///   and the report, are of the days that were logged in full.
/// - The longest sleep belongs whole to the day it began, and the total has only the hours up to
///   midnight. So the longest can be more than all the sleep of its day.
/// - A sleep that is running, or that nobody ended, is in the total and never the longest.
/// - A feed both parents logged is two feeds everywhere, until one is taken out on Today. A sleep
///   both timed is one stretch at once.
/// - None logged is said in words, or with a dash. Only of today is it "0 feeds" on the tiles
///   and with Siri's last feed: that day isn't over. The numbers a shortcut gets are numbers.
/// - Food is never one of the feeds. Every place names it apart.
/// - A day she nursed is never short of milk. Today and the widget have what was in bottles
///   without a verdict, and Siri leaves the goal out.
/// - What was logged while this phone was off counts from then and only what others logged, so it
///   can be more than Today's tile above it, which begins at midnight, and less.
/// - From two weeks on, a family that logged no diaper in a week has "none logged yet" on Today, and
///   no goal for them with Siri or in a widget.
/// - The spreadsheet has the entries as written: no end for a timer nobody stopped.
@MainActor
final class SameDayEverywhereTests: XCTestCase {
    private let keys = [Prefs.unitKey, Goals.customKey, Goals.phoneKey, LongSleep.answeredKey, Prefs.lastBottleKey]
    private var before: [String: Any] = [:]
    private var logged: ((Baby, NSManagedObjectContext) -> Void)?
    private let zone = NSTimeZone.default
    /// By place and number: how often, and the first one.
    private var differences: [String: (count: Int, first: String)] = [:]

    override func setUp() async throws {
        for key in keys { before[key] = Prefs.defaults.object(forKey: key) }
        // Each save would fit the units to what is in the log.
        (logged, Logbook.anyEntryLogged) = (Logbook.anyEntryLogged, nil)
    }

    override func tearDown() async throws {
        for key in keys { Prefs.defaults.set(before[key], forKey: key) }
        Logbook.anyEntryLogged = logged
        NSTimeZone.default = zone
    }

    private func check(_ place: String, _ what: String, _ said: String?, _ truth: String?, _ log: String) {
        guard said != truth else { return }
        let key = "\(place), \(what)", old = differences[key]
        differences[key] = ((old?.count ?? 0) + 1, old?.first ?? "\(said ?? "nothing") and not \(truth ?? "nothing"), in \(log)")
    }

    func testEveryPlaceSaysTheSameOfADay() async throws {
        for number in 0..<300 {
            // Two where the clocks change at 2 or 3 AM, and one where they change at midnight.
            NSTimeZone.default = TimeZone(identifier: ["America/Los_Angeles", "Europe/Berlin", "America/Santiago"][number % 3])!
            let unit: VolumeUnit = number % 2 == 0 ? .ounces : .milliliters
            Prefs.defaults.set(unit.rawValue, forKey: Prefs.unitKey)
            for key in [Goals.customKey, Goals.phoneKey, LongSleep.answeredKey] { Prefs.defaults.removeObject(forKey: key) }
            let log = try FamilyLog(number: number)
            for (index, baby) in log.babies.enumerated() {
                let name = "log \(number), \(baby.displayName), \(Calendar.current.timeZone.identifier), now \(log.now.formatted(.iso8601))"
                try await compare(log, baby, log.truth(index), unit: unit, name)
            }
        }
        for (key, found) in differences.sorted(by: { $0.key < $1.key }) { XCTFail("\(key): \(found.count) times, first \(found.first)") }
    }

    // MARK: Every place

    private func compare(_ log: FamilyLog, _ baby: Baby, _ truth: Truth, unit: VolumeUnit, _ name: String) async throws {
        let now = log.now, logbook = log.logbook, context = log.context, calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        func day(_ back: Int) -> Date { calendar.startOfDay(for: calendar.date(byAdding: .day, value: -back, to: today)!) }
        /// "2026-05-01"
        func label(_ day: Date) -> String {
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
        }
        func text(_ day: Date) -> String { "\(label(day)), \(name)" }

        /// The numbers behind a screen.
        func numbers(_ place: String, _ said: DaySummary, _ day: Date) {
            let is_ = truth.day(day)
            check(place, "feeds", "\(said.feeds)", "\(is_.feeds)", text(day))
            check(place, "food", "\(said.foods)", "\(is_.foods)", text(day))
            check(place, "milk", unit.format(ml: said.bottleML), unit.format(ml: is_.milk), text(day))
            check(place, "nursing", Format.duration(said.nursingSeconds), Format.duration(is_.nursing), text(day))
            check(place, "wet", "\(said.wet)", "\(is_.wet)", text(day))
            check(place, "dirty", "\(said.dirty)", "\(is_.dirty)", text(day))
            check(place, "diapers", "\(said.diapers)", "\(is_.diapers)", text(day))
            check(place, "sleep", Format.duration(said.sleepSeconds), Format.duration(is_.sleep), text(day))
            check(place, "stretches", "\(said.sleeps)", "\(is_.stretches)", text(day))
        }

        // Today: the tiles, and the line beside each day under them.
        let shown = try context.fetch(TodayLog.request(for: baby, now: now))
        let tiles = DaySummary(entries: shown, day: now, now: now)
        numbers("Today's tiles", tiles, today)
        for section in TodayLog.days(shown, now: now) { numbers("Today's days", section.summary, section.day) }

        // Calendar, a month at a time.
        let month = calendar.dateInterval(of: .month, for: now)!
        let from = calendar.date(byAdding: .day, value: -1, to: month.start)!
        let byDay = DayGrouping.byDay(try context.fetch(LogEntry.request(for: baby, from: from, to: calendar.date(byAdding: .day, value: 1, to: month.end)!)))
        for back in 0..<16 where day(back) >= month.start {
            let totals = MonthGrid.totals(of: day(back), byDay: byDay, now: now), is_ = truth.day(day(back)), words = MonthGrid.words(totals, unit: unit)
            numbers("Calendar", totals, day(back))
            check("Calendar's words", "feeds", words.feeds, is_.feeds > 0 ? Format.count(is_.feeds, "feed") + (is_.milk > 0 ? " · \(unit.format(ml: is_.milk))" : "") : "no feeds logged", text(day(back)))
            check("Calendar's words", "diapers", words.diapers, is_.diapers > 0 ? "\(is_.wet) wet · \(is_.dirty) dirty" : "no diapers logged", text(day(back)))
            check("Calendar's words", "sleep", words.sleep, is_.sleep > 0 ? Format.duration(is_.sleep) : "no sleep logged", text(day(back)))
        }

        // Trends.
        let read = logbook.entries(for: baby, from: AskContext.start(now: now), in: context)
        let stats = TrendMath.stats(entries: read, days: 14, now: now)
        for stat in stats {
            numbers("Trends", stat.summary, stat.day)
            check("Trends", "longest sleep", Format.duration(stat.longestSleep), Format.duration(truth.day(stat.day).longest), text(stat.day))
        }

        // The pediatrician's report, as it is printed.
        let report = ReportContent(babyName: baby.displayName, birthDate: baby.birthDate, age: "", stats: Array(stats.suffix(8)), entries: read, growth: [], milestones: [], unit: unit, now: now)
        for (row, stat) in zip(report.rows.reversed(), stats.reversed()) {
            let is_ = truth.day(stat.day)
            func none(_ text: String) -> String? { text == "–" ? nil : text }
            func some(_ number: Int) -> String? { number > 0 ? "\(number)" : nil }
            func some(_ seconds: Double) -> String? { seconds > 0 ? Format.duration(seconds) : nil }
            check("The report", "feeds", none(row[1]), some(is_.feeds), text(stat.day))
            check("The report", "food", none(row[2]), some(is_.foods), text(stat.day))
            check("The report", "milk", none(row[3]), is_.milk > 0 ? unit.format(ml: is_.milk) : nil, text(stat.day))
            check("The report", "nursing", none(row[4]), some(is_.nursing), text(stat.day))
            check("The report", "wet", none(row[5]) ?? "0", "\(is_.wet)", text(stat.day))
            check("The report", "dirty", none(row[6]) ?? "0", "\(is_.dirty)", text(stat.day))
            check("The report", "sleep", none(row[7]), some(is_.sleep), text(stat.day))
            check("The report", "longest sleep", none(row[8]), some(is_.longest), text(stat.day))
        }

        // The spreadsheet, added up by whoever opens it.
        let lines = String(decoding: try Backup.csvData(baby: baby, in: context, timeZone: calendar.timeZone), as: UTF8.self).components(separatedBy: "\r\n")
        let columns = lines[0].components(separatedBy: ",")
        var cells: [String: [[String]]] = [:]
        for line in lines.dropFirst() where !line.isEmpty {
            let row = line.components(separatedBy: ",")
            cells[String(row[columns.firstIndex(of: "started_at")!].prefix(10)), default: []].append(row)
        }
        for back in 0..<8 {
            let is_ = truth.day(day(back)), rows = cells[label(day(back))] ?? []
            func count(_ column: String, _ values: Set<String>) -> String { "\(rows.filter { values.contains($0[columns.firstIndex(of: column)!]) }.count)" }
            check("The spreadsheet", "feeds", count("kind", ["bottle", "nursing"]), "\(is_.feeds)", text(day(back)))
            check("The spreadsheet", "wet", count("diaper", ["wet", "both"]), "\(is_.wet)", text(day(back)))
            check("The spreadsheet", "dirty", count("diaper", ["dirty", "both"]), "\(is_.dirty)", text(day(back)))
            let milk = rows.filter { $0[columns.firstIndex(of: "kind")!] == "bottle" }.reduce(0) { $0 + (Double($1[columns.firstIndex(of: "amount_ml")!]) ?? 0) }
            check("The spreadsheet", "milk", unit.format(ml: milk), unit.format(ml: is_.milk), text(day(back)))
        }

        // Siri and Shortcuts.
        for back in [0, 1, 2, 5] {
            let is_ = truth.day(day(back)), said = try await DaySummaryEntity.load(day: day(back), babyID: baby.id, now: now, logbook: logbook)
            spoken("Siri's day", said.spoken, is_, unit: unit, text(day(back)))
            check("Siri's day", "sleep", number("(?<=had |, )[a-z0-9 ]+(?= of sleep[.])", in: said.spoken), is_.sleep > 0 ? Format.spokenDuration(is_.sleep) : nil, text(day(back)))
            check("Siri's day", "nursing", number("[0-9]+(?= minutes? nursing)", in: said.spoken), is_.nursing > 0 ? "\(Int(is_.nursing / 60))" : nil, text(day(back)))
            check("Siri's day", "a very long sleep", number("(?<=One sleep of )[a-z0-9 ]+(?= is very long)", in: said.spoken), truth.long(from: day(back), to: day(back - 1), birth: baby.birthDate).first.map(Format.spokenDuration), text(day(back)))
            check("A shortcut", "numbers", "\(said.feeds) \(said.wet) \(said.dirty) \(said.bottleText)", "\(is_.feeds) \(is_.wet) \(is_.dirty) \(unit.format(ml: is_.milk))", text(day(back)))
        }
        let is_ = truth.day(today)
        if is_.feeds + is_.diapers > 0 { spoken("Siri's last feed", SpokenStatus(now: now, unit: unit, summary: tiles).today, is_, unit: unit, text(today)) }

        // Ask, as the model gets it.
        let custom = logbook.goals(setFor: baby, in: context)
        let ask = AskContext.build(babyName: baby.displayName, birthDate: baby.birthDate, entries: try AskContext.entries(for: baby, in: context, now: now), unit: unit, now: now, custom: custom, in: .unitedStates).components(separatedBy: "\n")
        func line(_ start: String) -> String? { ask.first { $0.hasPrefix(start) } }
        for back in 0..<15 {
            let is_ = truth.day(day(back)), label = day(back).formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
            guard let row = back == 0 ? line("Today so far") : ask.first(where: { $0.hasPrefix("\(label): ") || $0.hasPrefix("Yesterday, \(label): ") }), !row.contains("nothing logged") else {
                check("Ask", "a day with nothing", "nothing", is_.feeds + is_.foods + is_.diapers > 0 || is_.sleep > 0 ? "something" : "nothing", text(day(back)))
                continue
            }
            spoken("Ask", row, is_, unit: unit, text(day(back)))
            check("Ask", "sleep", number("(?<=slept )[0-9hm< ]*[hm]", in: row), is_.sleep > 0 ? Format.duration(is_.sleep) : nil, text(day(back)))
            check("Ask", "nursing", number("(?<=nursed )[0-9hm< ]*[hm]", in: row), is_.nursing > 0 ? Format.duration(is_.nursing) : nil, text(day(back)))
            check("Ask", "longest sleep", number("(?<=longest )[0-9hm< ]*[hm]", in: row), is_.sleep > 0 && is_.longest > 0 ? Format.duration(is_.longest) : nil, text(day(back)))
        }
        // Today's sleep and that of the week before, and not of the week before that.
        let longest = (0..<8).map { truth.day(day($0)).longest }.max()!
        check("Ask", "longest sleep of the week", line("Longest single sleep").flatMap { number("(?<=today: )[0-9hm< ]*[hm]", in: $0) }, longest > 0 ? Format.duration(longest) : nil, name)

        // Sunday's notification has the seven days before it, Trends' tile the same days.
        let week = try XCTUnwrap(WeeklyDigest.weeks(until: now, in: context, logbook: logbook, now: now, isShared: { _ in false }).first { $0.name == baby.displayName }).this
        let days = (1..<8).map { truth.day(day($0)) }, average = DayAverages(Array(stats.dropLast().suffix(7)))
        check("The digest", "feeds", "\(week.feeds)", "\(days.reduce(0) { $0 + $1.feeds })", name)
        check("The digest", "food", "\(week.foods)", "\(days.reduce(0) { $0 + $1.foods })", name)
        check("The digest", "wet", "\(week.wet)", "\(days.reduce(0) { $0 + $1.wet })", name)
        check("The digest", "dirty", "\(week.dirty)", "\(days.reduce(0) { $0 + $1.dirty })", name)
        check("The digest", "longest sleep", Format.duration(week.longestSleep), Format.duration(days.map(\.longest).max()!), name)
        check("The digest", "milk a day", unit.format(ml: week.bottleMLPerDay), unit.format(ml: average.bottleML), name)
        check("The digest", "sleep a day", Format.duration(week.sleepPerDay), Format.duration(average.sleepSeconds), name)
        let typical = try XCTUnwrap(line("This week") ?? line("Nothing has been logged")), full = average.days > 0
        check("Ask", "feeds a day", number("[0-9.]+(?= milk feed)", in: typical), full && average.feeds > 0 ? String(format: "%.1f", average.feeds).replacingOccurrences(of: ".0", with: "") : nil, name)
        check("Ask", "milk a day", number("[0-9.]+ (oz|ml)(?= by bottle)", in: typical), full && average.bottleML > 0 ? unit.format(ml: average.bottleML) : nil, name)
        check("The report", "feeds a day", report.average?[1], full ? average.feeds > 0 ? String(format: "%.1f", average.feeds) : "–" : nil, name)
        check("The report", "milk a day", report.average?[3], full ? average.bottleML > 0 ? unit.format(ml: average.bottleML) : "–" : nil, name)
        check("The report", "sleep a day", report.average?[7], full ? average.sleepSeconds > 0 ? Format.duration(average.sleepSeconds) : "–" : nil, name)

        // A sleep too long to be one, wherever its hours are in a number.
        func long(_ lengths: [TimeInterval]) -> String? { lengths.first.map(Format.duration) }
        check("Today", "a very long sleep", long(LongSleep.find(in: shown, birthDate: baby.birthDate, from: day(1), now: now).map(\.length)), long(truth.long(from: day(1), birth: baby.birthDate)), name)
        check("Trends", "a very long sleep", long(LongSleep.find(in: read, birthDate: baby.birthDate, from: stats[0].day, now: now).map(\.length)), long(truth.long(from: stats[0].day, birth: baby.birthDate)), name)
        check("The digest", "a very long sleep", long(week.longSleep > 0 ? [week.longSleep] : []), long(truth.long(from: day(7), to: today, birth: baby.birthDate)), name)
        // The report's days begin with the first one that has anything, or the one she was born on.
        let isShown = { (stat: DayStat) in stat.day >= calendar.startOfDay(for: baby.birthDate!) || stat.summary.feeds + stat.summary.foods + stat.summary.diapers > 0 || stat.summary.sleepSeconds > 0 }
        let printed = report.footnote?.components(separatedBy: "may have run on: ").dropFirst().first?.components(separatedBy: ", ").map { $0.components(separatedBy: " on ")[0] } ?? []
        check("The report", "very long sleeps", printed.joined(separator: ", "),
              truth.long(from: stats.suffix(8).first(where: isShown)?.day ?? today, birth: baby.birthDate).map(Format.duration).joined(separator: ", "), name)

        // When she was last fed. Today has two days, Ask two weeks.
        let fed = truth.lastFeed
        func stamp(_ date: Date?) -> String? { date?.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()) }
        check("Siri and the widgets", "last feed", stamp(logbook.lastFeed(for: baby, in: context)?.startedAt), stamp(fed), name)
        check("The watch", "last feed", stamp((logbook.watchStatus(for: baby, in: context, now: now)["lastFeed"] as? TimeInterval).map(Date.init(timeIntervalSince1970:))), stamp(fed), name)
        check("The alarm", "last feed", stamp(FeedAlerts.outlook(logbook: logbook, in: context, for: baby, now: now)?.alarm.feed), stamp(fed), name)
        check("Today", "last feed", stamp(shown.first { $0.kind.isFeed }?.startedAt), fed.flatMap { $0 >= day(1) ? stamp($0) : nil }, name)
        let last = line("Last milk feed")
        check("Ask", "last feed", last == nil ? nil : fed.flatMap { last!.contains(", \(stamp($0)!) (") ? stamp($0) : last }, fed.flatMap { $0 >= day(15) ? stamp($0) : nil }, name)

        try goals(log, baby, shown, tiles, custom, ask, unit: unit, name)
        // Since midnight, and since a time that is no edge of anything.
        for since in [today, max(day(1), now.addingTimeInterval(-Double(3 + abs(name.count * 7) % 20) * 3600 - 137))] {
            whileOff(log, baby, shown, truth, since: since, unit: unit, name)
        }
    }

    /// All of it logged on the other phone.
    private func whileOff(_ log: FamilyLog, _ baby: Baby, _ shown: [LogEntry], _ truth: Truth, since: Date, unit: VolumeUnit, _ name: String) {
        let phone = Prefs.defaults.object(forKey: Prefs.deviceIDKey), end = Calendar.current.dateInterval(of: .day, for: log.now)!.end
        Prefs.defaults.set("a-phone-that-logged-nothing", forKey: Prefs.deviceIDKey)
        defer { Prefs.defaults.set(phone, forKey: Prefs.deviceIDKey) }
        let due = WhileOff.Due(ended: [baby.id!: end], since: since, shown: nil), is_ = truth.during(DateInterval(start: since, end: end))
        let said = TodayFacts(baby: baby, now: log.now, logbook: log.logbook, in: log.context).missed(due, among: shown, unit: unit)?.children.first
        let text = "since \(since.formatted(.iso8601)), \(name)", line = said?.line ?? ""
        // Her last meal is on the card above it, and one alone isn't told twice.
        for (what, word, count) in [("feeds", "feed", is_.feeds), ("food", "meal", is_.foods)] {
            let told = number("[0-9]+(?= \(word))", in: line)
            check("While off", what, count == 1 ? told ?? "1" : told, count > 0 ? "\(count)" : nil, text)
        }
        check("While off", "diapers", number("[0-9]+(?= (wet |dirty )?diaper)", in: line), is_.diapers > 0 ? "\(is_.diapers)" : nil, text)
        check("While off", "dirty", number("[0-9]+(?= dirty)", in: line), is_.dirty > 0 ? "\(is_.dirty)" : nil, text)
        check("While off", "the last sleep", number("(?<= to ).*", in: line), truth.lastWoke.flatMap { $0 >= since ? Format.time($0) : nil }, text)
        guard let numbers = said?.numbers else { return }
        check("While off", "wet", "\(numbers.wet)", "\(is_.wet)", text)
        check("While off", "milk", unit.format(ml: numbers.milk), unit.format(ml: is_.milk), text)
    }

    private func number(_ pattern: String, in text: String) -> String? {
        text.range(of: pattern, options: .regularExpression).map { text[$0].trimmingCharacters(in: .whitespaces) }
    }

    /// A sentence with the numbers in it. What isn't in it was none.
    private func spoken(_ place: String, _ said: String, _ is_: Truth.Day, unit: VolumeUnit, _ name: String) {
        check(place, "feeds", number("[0-9]+(?= (milk )?feed)", in: said) ?? "0", "\(is_.feeds)", name)
        if place != "Siri's last feed" { check(place, "food", number("[0-9]+(?= food entr)", in: said) ?? "0", "\(is_.foods)", name) }
        check(place, "milk", number("[0-9.]+ (oz|ml)(?= by bottle)", in: said), is_.milk > 0 ? unit.format(ml: is_.milk) : nil, name)
        check(place, "wet", number("[0-9]+(?= wet)", in: said) ?? "0", "\(is_.wet)", name)
        check(place, "dirty", number("[0-9]+(?= dirty)", in: said) ?? "0", "\(is_.dirty)", name)
    }

    // MARK: Goals

    private func goals(_ log: FamilyLog, _ baby: Baby, _ shown: [LogEntry], _ tiles: DaySummary, _ custom: [Goal.Kind: Double], _ ask: [String], unit: VolumeUnit, _ name: String) throws {
        let now = log.now, logbook = log.logbook, context = log.context, calendar = Calendar.current
        let facts = TodayFacts(baby: baby, now: now, logbook: logbook, in: context)
        let onToday = facts.goals(for: tiles, lastFeed: shown.first { $0.kind.isFeed }?.startedAt, newborn: NewbornLog(shown, now: now), custom: custom)
        let weight = logbook.latestWeight(for: baby, in: context)
        /// As the widgets and Siri ask.
        func elsewhere(_ summary: DaySummary, at date: Date, nurses: Bool) -> [Goal] {
            Goals.evaluate(summary: summary, lastFeed: logbook.lastFeed(for: baby, in: context)?.startedAt, stage: baby.guideStage(on: date), ageDays: baby.ageDays(on: date), weightGrams: weight?.grams, weighedAt: weight?.at,
                           birth: weight?.birth, nurses: nurses, logsDiapers: logbook.logsDiapers(for: baby, now: date, in: context), custom: custom, now: date)
        }
        let siri = Goals.spoken(elsewhere(tiles, at: now, nurses: logbook.mostlyNurses(baby, now: now, in: context))).components(separatedBy: ", ")
        let targets = ask.first { $0.hasPrefix("Targets for a whole day: ") } ?? ""
        for goal in onToday where goal.kind != .feedGap {
            let word = [Goal.Kind.feeds: "feeds", .volume: unit == .ounces ? "ounces" : "milliliters", .wet: "wet", .dirty: "dirty", .sleep: "sleep"][goal.kind]!
            let said = siri.first { $0.hasSuffix(word) || $0 == "no sleep logged" && goal.kind == .sleep }
            // What is in bottles can't be held against a goal for all of her milk. Today has "+ 3 nursings" then.
            check("Siri", "\(goal.kind) goal", said == nil ? "no goal" : "a goal", goal.kind == .volume && tiles.nursingCount > 0 || goal.detail.hasPrefix("none logged yet") && goal.unit != "h" ? "no goal" : "a goal", name)
            guard let said, goal.kind != .sleep, let part = number("[0-9.]+(?= of)", in: said), let whole = number("(?<=of )[0-9.]+", in: said) else { continue }
            // "24 of 24" is a goal she has reached.
            check("Today and Siri", "\(goal.kind) goal reached", Double(part)! >= Double(whole)! ? "reached: \(said)" : "not reached: \(said)", goal.status == .done ? "reached: \(said)" : "not reached: \(said)", "\(goal.detail), \(name)")
            check("Today and Siri", "\(goal.kind) goal", VolumeUnit.trim(Double(whole)!.rounded()), VolumeUnit.trim(Goals.shown(goal.target, goal.kind, unit: unit)), name)
            let asked = [Goal.Kind.feeds: "[0-9.]+(?= milk feeds)", .volume: "[0-9.]+(?= (oz|ml) of milk)", .wet: "[0-9.]+(?= wet)", .dirty: "[0-9.]+(?= dirty)"][goal.kind]!
            check("Today and Ask", "\(goal.kind) goal", number(asked, in: targets), VolumeUnit.trim(Double(whole)!.rounded()), name)
        }

        // A widget is drawn hours before it is looked at, also for after midnight.
        let entries = logbook.entries(for: baby, from: calendar.date(byAdding: .day, value: -2, to: calendar.startOfDay(for: now))!, in: context)
        for hours in [0, 1, 4] {
            let date = now.addingTimeInterval(Double(hours) * 3600)
            let widget = DaySummary(entries: entries, day: date, now: date), then = try context.fetch(TodayLog.request(for: baby, now: date)), later = DaySummary(entries: then, day: date, now: date)
            func all(_ s: DaySummary) -> String { "\(s.feeds) feeds, \(unit.format(ml: s.bottleML)), \(s.wet) wet, \(s.dirty) dirty, \(Format.duration(s.sleepSeconds)), from \(s.coveredFrom?.formatted(.iso8601) ?? "midnight")" }
            check("A widget", "totals \(hours) h later", all(widget), all(later), name)
            func aims(_ goals: [Goal]) -> String { goals.map { "\($0.kind) \(Int($0.target))" }.joined(separator: ", ") }
            let its = TodayFacts(baby: baby, now: date, logbook: logbook, in: context).goals(for: later, lastFeed: nil, custom: custom)
            check("A widget", "goals \(hours) h later", aims(elsewhere(widget, at: date, nurses: Logbook.mostlyNurses(entries, now: date))), aims(its), name)
        }
    }
}

// MARK: What was written

/// A log as its parents wrote it, added up a minute at a time.
private struct Truth {
    struct Day {
        var feeds = 0, foods = 0, wet = 0, dirty = 0, diapers = 0, stretches = 0
        var milk = 0.0, nursing = 0.0, sleep = 0.0, longest = 0.0
    }

    let written: [EntryDraft]
    let now: Date
    private let sleeps: [(from: Date, to: Date, isEnded: Bool)]

    init(_ written: [EntryDraft], now: Date) {
        (self.written, self.now) = (written, now)
        let naps = written.filter { $0.kind == .sleep }
        sleeps = naps.indices.map { (naps[$0].startedAt, Self.end(of: $0, in: naps, atMost: 16, now: now), naps[$0].endedAt != nil) }
    }

    /// When she was asleep, for one day. Overlapping ones are one: her parents each timed it. So
    /// are two that touch. What is still ahead of now isn't sleep she has had. And of a sleep of
    /// more than a day, a timer nobody stopped, only the days it began and ended on count: no
    /// screen reads further than the day before and the one after.
    private func stretches(for day: DateInterval, _ isCounted: (Bool) -> Bool = { _ in true }) -> [DateInterval] {
        let dayBefore = Calendar.current.dateInterval(of: .day, for: day.start.addingTimeInterval(-3600))!.start
        var result: [DateInterval] = []
        for (from, end, isEnded) in sleeps.sorted(by: { $0.from < $1.from }) where from >= dayBefore && from < day.end.addingTimeInterval(86_400) && isCounted(isEnded) {
            let to = min(end, now)
            guard to > from else { continue }
            if let last = result.last, from <= last.end { result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, to)) } else { result.append(DateInterval(start: from, end: to)) }
        }
        return result
    }

    /// Longer than she can well have slept, the longest first: 10 hours under 13 weeks, then 14.
    /// Each by itself, for it is the entry that has to be put right.
    func long(from day: Date, to end: Date = .distantFuture, birth: Date?) -> [TimeInterval] {
        let dayBefore = Calendar.current.date(byAdding: .day, value: -1, to: day)!
        return sleeps.filter { $0.from >= dayBefore && $0.to > day && $0.from < end }
            .filter { $0.to.timeIntervalSince($0.from) > (ChildAge.days(birthDate: birth!, on: $0.from) < 91 ? 10 : 14) * 3600 }
            .map { $0.to.timeIntervalSince($0.from) }.sorted(by: >)
    }

    /// One nobody ended goes on until now if it is the last. If not it was over by the time the
    /// next one began, when that is within so many hours. After a day it was forgotten.
    private static func end(of index: Int, in all: [EntryDraft], atMost hours: Double, now: Date) -> Date {
        let this = all[index]
        if let end = this.endedAt { return end }
        if this.kind == .nursing, this.label.isEmpty { return this.startedAt }   // told to Siri once she had eaten
        let after = all.indices.filter { $0 != index && all[$0].startedAt >= this.startedAt }.map { all[$0] }
        // Begun on both phones in the same minute, both are the last.
        if !after.contains(where: { $0.startedAt > this.startedAt || $0.endedAt != nil }) { return now.timeIntervalSince(this.startedAt) <= 24 * 3600 ? now : this.startedAt }
        let next = after.map(\.startedAt).min()!
        return next.timeIntervalSince(this.startedAt) <= hours * 3600 ? min(next, now) : this.startedAt
    }

    var lastFeed: Date? { written.filter { $0.kind == .bottle || $0.kind == .nursing }.map(\.startedAt).max() }

    /// Nil while she sleeps, and with no sleep that has a length.
    var lastWoke: Date? {
        if let newest = sleeps.map(\.from).max(), sleeps.contains(where: { $0.from == newest && !$0.isEnded && $0.to == now }), !sleeps.contains(where: { $0.from == newest && $0.isEnded }) { return nil }
        return sleeps.max { $0.to < $1.to }.flatMap { $0.to > $0.from ? $0.to : nil }
    }

    func day(_ date: Date) -> Day { during(Calendar.current.dateInterval(of: .day, for: date)!) }

    func during(_ span: DateInterval) -> Day {
        var day = Day()
        for draft in written where draft.startedAt >= span.start && draft.startedAt < span.end {
            switch draft.kind {
            case .bottle: day.feeds += 1; day.milk += draft.amountML
            case .nursing: day.feeds += 1
            case .solid: day.foods += 1
            case .diaper:
                day.diapers += 1
                if draft.diaper != .dirty { day.wet += 1 }
                if draft.diaper != .wet { day.dirty += 1 }
            default: break
            }
        }
        let nursed = written.filter { $0.kind == .nursing }
        for (index, draft) in nursed.enumerated() where draft.startedAt >= span.start && draft.startedAt < span.end {
            day.nursing += max(0, Self.end(of: index, in: nursed, atMost: 2, now: now).timeIntervalSince(draft.startedAt))
        }
        for sleep in stretches(for: span) {
            guard let part = sleep.intersection(with: span), part.duration > 0 else { continue }
            day.sleep += part.duration
            day.stretches += 1
        }
        // A night is whole on the day it began, so this can be more than all the sleep of that
        // day. One that is still going on, or that nobody ended, has no length to go by.
        day.longest = stretches(for: span) { $0 }.filter { $0.start >= span.start && $0.start < span.end }.map(\.duration).max() ?? 0
        return day
    }
}

private struct FamilyLog {
    let now: Date
    let logbook: Logbook
    private(set) var babies: [Baby] = []
    private var written: [[EntryDraft]] = []

    var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    func truth(_ baby: Int) -> Truth { Truth(written[baby], now: now) }

    init(number: Int) throws {
        var dice = Dice(seed: UInt64(number) + 1_000)
        let calendar = Calendar.current
        let some = Date(timeIntervalSince1970: 1_767_225_600 + Double(dice.roll(0...300)) * 86_400)
        // Within a week of the clocks changing, for a third of them on the day itself.
        let change = calendar.timeZone.nextDaylightSavingTimeTransition(after: some) ?? some
        let hours = dice.isLucky(1, in: 3) ? dice.roll(1...26) : dice.roll(27...170)
        now = Date(timeIntervalSince1970: (change.timeIntervalSince1970 / 60).rounded() * 60).addingTimeInterval(Double(hours * 60 + dice.roll(0...59)) * 60)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        let age = dice.pick([1, 2, 4, 6, 9, 13, 20, 27, 40, 100, 182, 200, 300, 500, 900])
        let birth = calendar.date(byAdding: .day, value: -age, to: calendar.startOfDay(for: now))!
        let daysLogged = min(age, dice.pick([0, 1, 1, 3, 9, 16, 16]))
        for name in number % 4 == 0 ? ["Mina", "Olivia"] : ["Mina"] {
            // Typed wrong at first and put right once there was a log.
            let isWrong = dice.isLucky(1, in: 6)
            let baby = try logbook.createBaby(name: name, birthDate: isWrong ? calendar.date(byAdding: .day, value: -dice.roll(1...40), to: birth)! : birth, in: context)
            babies.append(baby)
            written.append([])
            let habits = (nurses: dice.isLucky(1, in: 2), bottles: dice.isLucky(3, in: 4), diapers: dice.isLucky(5, in: 6), sleeps: dice.isLucky(5, in: 6))
            // Mina was put on this phone some time that day, not at midnight.
            var at = max(birth, calendar.date(byAdding: .day, value: -daysLogged, to: calendar.startOfDay(for: now))!.addingTimeInterval(Double(dice.roll(0...1200)) * 60))
            while at < now { at = try live(from: at, age: age, habits: habits, &dice) }
            try aheadOfTheClock(&dice)
            if isWrong { baby.birthDate = ChildAge.birthday(picked: birth) }
            if dice.isLucky(1, in: 5) { Goals.setCustom([.feeds: 9, .volume: dice.pick([600, 20 * VolumeUnit.millilitersPerOunce]), .sleep: 13], for: baby.id) }
        }
        try context.save()
    }

    private mutating func live(from woke: Date, age: Int, habits: (nurses: Bool, bottles: Bool, diapers: Bool, sleeps: Bool), _ dice: inout Dice) throws -> Date {
        func after(_ minutes: Int) -> Date { woke.addingTimeInterval(Double(minutes) * 60) }
        if dice.isLucky(1, in: 50) { return after(dice.roll(600...2400)) }
        let hour = Calendar.current.component(.hour, from: woke), isNight = hour >= 19 || hour < 5
        let awake = age < 60 ? dice.roll(30...90) : dice.roll(90...260)
        // One in forty is a timer that ran on.
        let asleep = dice.isLucky(1, in: 40) ? dice.roll(620...1100) : isNight ? dice.roll(60...(age < 60 ? 260 : 600)) : dice.roll(20...130)

        var feed = EntryDraft(kind: habits.nurses && (!habits.bottles || dice.isLucky(1, in: 2)) ? .nursing : .bottle, startedAt: after(dice.roll(0...25)))
        if feed.kind == .bottle {
            // Half ounces or tens of milliliters, and one bottle in twenty she left full.
            feed.amountML = dice.isLucky(1, in: 20) ? 0 : dice.isLucky(1, in: 2) ? Double(dice.roll(2...12)) * VolumeUnit.millilitersPerOunce / 2 : Double(dice.roll(2...20)) * 10
        } else {
            feed.side = dice.pick([.left, .right])
            feed.endedAt = feed.startedAt.addingTimeInterval(Double(dice.roll(0...45)) * 60)
            // Left running with its side log, or told to Siri on 1.1.1 without any.
            if feed.endedAt! > now || dice.isLucky(1, in: 10) { feed.endedAt = nil }
            if feed.endedAt == nil, dice.isLucky(1, in: 2) { feed.label = "left:\(Int(feed.startedAt.timeIntervalSince1970))" }
        }
        try write(feed)
        // Her other parent logged the same one, and not to the minute.
        if dice.isLucky(1, in: 12) {
            feed.startedAt = feed.startedAt.addingTimeInterval(Double(dice.roll(-6...6)) * 60)
            if let end = feed.endedAt { feed.endedAt = max(end, feed.startedAt) }
            if feed.kind == .nursing, !feed.label.isEmpty { feed.label = "left:\(Int(feed.startedAt.timeIntervalSince1970))" }
            try write(feed)
        }
        if habits.diapers, dice.isLucky(4, in: 5) {
            var diaper = EntryDraft(kind: .diaper, startedAt: after(dice.roll(5...awake)))
            diaper.diaper = dice.pick([.wet, .wet, .wet, .dirty, .both])
            try write(diaper)
        }
        if age > 180, dice.isLucky(3, in: 4) { try write(EntryDraft(kind: .solid, startedAt: after(dice.roll(30...awake)))) }
        if dice.isLucky(1, in: 12) {
            var weight = EntryDraft(kind: .growth, startedAt: after(dice.roll(5...awake)))
            weight.weightGrams = Double(3200 + min(age, 200) * 25 + dice.roll(0...300))
            try write(weight)
        }
        guard habits.sleeps, dice.isLucky(9, in: 10) else { return after(awake + asleep) }
        var sleep = EntryDraft(kind: .sleep, startedAt: after(awake))
        sleep.endedAt = after(awake + asleep) > now || dice.isLucky(1, in: 15) ? nil : after(awake + asleep)
        // Up to 1.1.1, "Woke up" the next evening made it one sleep of a day and more.
        if dice.isLucky(1, in: 60), after(awake + 2400) < now { sleep.endedAt = after(awake + dice.roll(1450...2400)) }
        try write(sleep)
        if dice.isLucky(1, in: 5) {
            // The other phone's: the same nap give or take, or an hour in the middle of the night.
            let isInside = asleep > 150 && dice.isLucky(1, in: 2)
            sleep.startedAt = after(awake + (isInside ? dice.roll(30...60) : dice.roll(-15...15)))
            sleep.endedAt = after(awake + (isInside ? dice.roll(70...140) : asleep + dice.roll(-20...20)))
            if sleep.endedAt! > now || sleep.endedAt! < sleep.startedAt { sleep.endedAt = nil }
            try write(sleep)
        }
        return after(awake + asleep)
    }

    /// The other phone's clock is a few minutes ahead of this one's.
    private mutating func aheadOfTheClock(_ dice: inout Dice) throws {
        guard dice.isLucky(1, in: 3) else { return }
        var draft = EntryDraft(kind: dice.pick([.bottle, .nursing, .diaper, .solid, .sleep]), startedAt: now.addingTimeInterval(Double(dice.roll(1...6)) * 60))
        switch draft.kind {
        case .bottle: draft.amountML = 90
        case .diaper: draft.diaper = .both
        case .nursing: draft.label = "right:\(Int(draft.startedAt.timeIntervalSince1970))"
        // She woke a few minutes from now.
        case .sleep: draft.endedAt = draft.startedAt; draft.startedAt = now.addingTimeInterval(-Double(dice.roll(20...300)) * 60)
        default: break
        }
        try write(draft, evenAhead: true)
    }

    private mutating func write(_ draft: EntryDraft, evenAhead: Bool = false) throws {
        guard draft.startedAt <= now || evenAhead else { return }
        let entry = try logbook.add(draft, to: babies[babies.count - 1], in: context, save: false)
        entry.endedAt = draft.endedAt   // 1.1.1 left "Mina nursed" open
        written[babies.count - 1].append(draft)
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
