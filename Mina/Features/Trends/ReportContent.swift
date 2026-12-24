import Foundation

/// Everything the pediatrician's PDF says, worked out as text before any of it
/// is drawn. A value, so Trends can tell when the file it made is out of date.
struct ReportContent: Equatable {
    struct Section: Equatable {
        let title: String
        var lines: [String]
        var footnote: String? = nil
    }

    static let columns = ["Day", "Feeds", "Food", "Bottle", "Nursing", "Wet", "Dirty", "Sleep", "Longest"]
    private static let blank = "–"

    let title: String
    let period: String
    let rows: [[String]]
    let average: [String]?
    let footnote: String?
    let sections: [Section]
    let fileName: String

    /// `stats` are the table's days, oldest first and ending today. `entries`
    /// fill the lists; `growth` and `milestones` are every one so far. All are
    /// newest first.
    init(babyName: String, birthDate: Date?, age: String, stats: [DayStat], entries: [LogEntry], growth: [LogEntry], milestones: [LogEntry], unit: VolumeUnit, calendar: Calendar = .current) {
        // The first visit is at three to five days: no blank days from before she was
        // born. One with something logged stays, or nobody sees that the birthday is wrong.
        let birth = birthDate.map { calendar.startOfDay(for: $0) } ?? .distantPast
        let stats = birth > stats.last?.day ?? .distantPast ? stats : Array(stats.drop { $0.day < birth && Self.isBlank($0) })
        func date(_ date: Date?) -> String { (date ?? .now).formatted(date: .abbreviated, time: .omitted) }
        func moment(_ entry: LogEntry) -> String { (entry.startedAt ?? .now).formatted(date: .abbreviated, time: .shortened) }

        title = [babyName, age].filter { !$0.isEmpty }.joined(separator: ", ")
        // The day her age is counted from, for the clinician to check whose page this
        // is. Not for a baby still "Arriving soon".
        let born = birthDate.flatMap { ChildAge.days(birthDate: $0, on: stats.last?.day ?? .now, calendar: calendar) < 0 ? nil : $0 }
            .map { "Born " + $0.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: calendar.timeZone)) }
        let covered = "Log for \(stats.first.map { date($0.day) } ?? "") to \(stats.last.map { date($0.day) } ?? "")"
        period = [born, covered].compactMap { $0 }.joined(separator: " · ")
        // A name can hold a slash, which would point the file at a folder that isn't there.
        fileName = babyName.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-") + "-week.pdf"

        rows = stats.map { stat in
            let s = stat.summary
            let day = stat.day.formatted(.dateTime.weekday(.abbreviated).day()) + (stat.isFull ? "" : "*")
            // A day nobody logged is blank, not a day without a feed.
            if Self.isBlank(stat) { return [day] + Array(repeating: Self.blank, count: Self.columns.count - 1) }
            return [day, "\(s.feeds)", "\(s.foods)", s.bottleML > 0 ? unit.format(ml: s.bottleML) : Self.blank, Self.duration(s.nursingSeconds),
                    "\(s.wet)", "\(s.dirty)", Self.duration(s.sleepSeconds), Self.duration(stat.longestSleep)]
        }
        let typical = DayAverages(stats)
        if typical.days > 0 {
            func number(_ value: Double) -> String { String(format: "%.1f", value) }
            average = ["Average", number(typical.feeds), number(typical.foods), typical.bottleML > 0 ? unit.format(ml: typical.bottleML) : Self.blank, Self.duration(typical.nursingSeconds),
                       number(typical.wet), number(typical.dirty), Self.duration(typical.sleepSeconds), Self.blank]
        } else {
            average = nil
        }
        let remarks = [
            stats.contains { !$0.isFull } ? "* Not a full day of logging, so left out of the average." : nil,
            typical.sleepNote,
            // A night from 9 PM is three hours of the first day's sleep and nine of its longest.
            stats.contains { $0.longestSleep > $0.summary.sleepSeconds } ? "Sleep is what fell on that day. Longest is a whole stretch, on the day it began, so it can be more." : nil,
        ].compactMap { $0 }
        footnote = remarks.isEmpty ? nil : remarks.joined(separator: " ")

        func note(_ entry: LogEntry) -> String { (entry.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        func hasNote(_ entry: LogEntry) -> Bool { !note(entry).isEmpty }
        /// With what a parent wrote next to it, often the reason for the visit.
        func text(_ entry: LogEntry, _ details: [String] = []) -> String {
            let notes = entry.kind != .note && hasNote(entry) ? [note(entry)] : []
            return ([entry.title(unit: unit)] + details + notes).joined(separator: " · ")
        }

        /// Newest first, and honest about what didn't fit.
        func section(_ title: String, _ matching: [LogEntry], limit: Int, footnote: String? = nil, line: (LogEntry) -> String) -> Section? {
            guard !matching.isEmpty else { return nil }
            var lines = matching.prefix(limit).map(line)
            if matching.count > limit { lines.append("and \(matching.count - limit) earlier, in Mina") }
            return Section(title: title, lines: lines, footnote: footnote)
        }
        // A log with nothing in it has no page to talk over.
        let development = entries.isEmpty && milestones.isEmpty ? nil
            : Self.development(birthDate: birthDate, stats: stats, milestones: milestones, calendar: calendar)
        // The milestones on her checklist have their dates there.
        let ticked = development?.ticked ?? []
        let notes = entries.filter { $0.kind == .note || ($0.kind == .milestone && !ticked.contains($0.label ?? "")) }
        // On a diaper, say: the table has only how many. A note on pumping is
        // about whoever pumped, not about her, so it stays in Mina.
        let elsewhere: Set<EntryKind> = [.note, .solid, .medicine, .temperature, .growth, .checkup, .vaccine, .pumping, .stash]
        let asides = entries.filter { hasNote($0) && !elsewhere.contains($0.kind) && ($0.kind != .milestone || ticked.contains($0.label ?? "")) }
        // Ticked or typed on both phones before they synced, a visit is two entries.
        // One on the schedule comes once, whatever the day; a "Weight check" of
        // another day is another one.
        let visits = entries.filter { $0.kind == .checkup || $0.kind == .vaccine }
        func copies(_ visit: LogEntry) -> [LogEntry] {
            guard let label = visit.label, !label.isEmpty, let day = visit.startedAt else { return [visit] }
            let isScheduled = CareSchedule.items.contains { $0.kind == visit.kind && $0.title == label }
            return visits.filter { $0.kind == visit.kind && $0.label == label && (isScheduled || $0.startedAt.map { calendar.isDate($0, inSameDayAs: day) } ?? false) }
        }
        let since = entries.last?.startedAt.map { ", since \(date($0))" } ?? ""
        sections = [
            section("Growth", growth, limit: 10, footnote: "Percentiles use WHO girls' standards and are not a diagnosis.") { entry in
                let percentiles = GrowthStandards.results(for: entry, birthDate: birthDate, calendar: calendar).map(\.label)
                return "\(date(entry.startedAt)): \(text(entry, percentiles))"
            },
            development?.section,
            section("Foods and allergens\(since)", entries.filter { $0.kind == .solid }, limit: 20) { entry in
                let allergens = SolidMetadata.decode(entry.label).allergens
                return "\(moment(entry)): \(text(entry, allergens.isEmpty ? [] : [allergens.joined(separator: ", ")]))"
            },
            section("Medicine and temperature\(since)", entries.filter { $0.kind == .medicine || $0.kind == .temperature }, limit: 20) { "\(moment($0)): \(text($0))" },
            section("Checkups and vaccines\(since)", visits.filter { copies($0).last === $0 }, limit: 20) { visit in
                // Newest first, so the earliest is the last, and its note comes first.
                let written = copies(visit).reversed().map(note).reduce(into: [String]()) { if !$1.isEmpty, !$0.contains($1) { $0.append($1) } }
                return "\(date(visit.startedAt)): \(([visit.title(unit: unit)] + written).joined(separator: " · "))"
            },
            section("Notes and milestones\(since)", notes, limit: 15) { "\(date($0.startedAt)): \(text($0))" },
            section("Notes on feeds, diapers, sleep and the rest\(since)", asides, limit: 15) { "\(moment($0)): \(text($0))" },
        ].compactMap { $0 }
    }

    /// The checklist she is in now, for the visit's conversation, and the labels
    /// of what is ticked on it. It must never read as a score: a milestone not
    /// ticked is one nobody noted, which says nothing about what she can do.
    /// Nil before she's born, without a birthday, and once she's past the last list.
    private static func development(birthDate: Date?, stats: [DayStat], milestones: [LogEntry], calendar: Calendar) -> (section: Section, ticked: Set<String>)? {
        guard let today = stats.last?.day, let birth = birthDate.map({ calendar.startOfDay(for: $0) }), birth <= today else { return nil }
        let list = Development.checklist(birthDate: birth, on: today, calendar: calendar)
        guard let months = calendar.dateComponents([.month], from: birth, to: today).month, months <= list.month,
              let reaches = calendar.date(byAdding: .month, value: list.month, to: birth) else { return nil }
        func date(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }

        let items = list.milestones.flatMap(\.items)
        let itemByLabel = Dictionary(items.map { (list.label($0), $0) }, uniquingKeysWith: { first, _ in first })
        let ticks = Tick.all(.milestone, among: milestones).filter { itemByLabel[$0.key] != nil }
        let ticked = Set(ticks.keys)
        // Which age: Mina has her birthday and no due date.
        var lines = ["Counted from her birthday, she \(reaches > today ? "reaches" : "reached") \(list.age) on \(date(reaches))."]
        // Newest first, and those of one moment in the same order each time.
        let dated = ticks.map { (label: $0.key, at: $0.value.entry.startedAt ?? today) }.sorted { ($0.at, $0.label) > ($1.at, $1.label) }
        lines += dated.map { "Ticked \(date($0.at)): \(itemByLabel[$0.label] ?? "")" }
        let rest = items.filter { !ticked.contains(list.label($0)) }
        if !rest.isEmpty {
            let why = ticked.isEmpty ? "None of these is ticked in Mina, so this page can't say which she does."
                : "The rest aren't ticked in Mina, which may only mean nobody has noted them."
            lines.append("\(why) To talk over: \(rest.joined(separator: "; ")).")
        }
        if Development.showsTummyTime(month: list.month) {
            // Today isn't over, and a day with none logged is one nobody wrote down.
            let days = stats.dropLast()
            let logged = days.map(\.tummySeconds).filter { $0 > 0 }
            if !logged.isEmpty {
                lines.append("Tummy time: \(Format.duration(TrendMath.average(logged))) a day, averaged over days with some logged (\(logged.count) of the last \(days.count)).")
            }
        }
        return (Section(title: "Development: the CDC's list for \(list.age)", lines: lines, footnote: Development.aboutMilestones), ticked)
    }

    private static func isBlank(_ stat: DayStat) -> Bool {
        stat.summary.feeds + stat.summary.foods + stat.summary.diapers == 0 && stat.summary.sleepSeconds <= 0
    }

    /// `Format.duration` calls nothing "<1m", which on paper reads as a baby who didn't sleep.
    private static func duration(_ seconds: TimeInterval) -> String { seconds > 0 ? Format.duration(seconds) : blank }
}
