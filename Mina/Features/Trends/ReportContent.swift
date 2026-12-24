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

    /// `stats` are the table's days, oldest first. `entries` fill the lists and
    /// `growth` is every measurement so far, both newest first.
    init(babyName: String, birthDate: Date?, age: String, stats: [DayStat], entries: [LogEntry], growth: [LogEntry], unit: VolumeUnit, calendar: Calendar = .current) {
        func date(_ date: Date?) -> String { (date ?? .now).formatted(date: .abbreviated, time: .omitted) }
        func moment(_ entry: LogEntry) -> String { (entry.startedAt ?? .now).formatted(date: .abbreviated, time: .shortened) }

        title = [babyName, age].filter { !$0.isEmpty }.joined(separator: ", ")
        period = "Log for \(stats.first.map { date($0.day) } ?? "") to \(stats.last.map { date($0.day) } ?? "")"
        // A name can hold a slash, which would point the file at a folder that isn't there.
        fileName = babyName.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-") + "-week.pdf"

        rows = stats.map { stat in
            let s = stat.summary
            let day = stat.day.formatted(.dateTime.weekday(.abbreviated).day()) + (stat.isFull ? "" : "*")
            // A day nobody logged is blank, not a day without a feed.
            guard s.feeds + s.foods + s.diapers > 0 || s.sleepSeconds > 0 else { return [day] + Array(repeating: Self.blank, count: Self.columns.count - 1) }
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
        footnote = stats.contains { !$0.isFull } ? "* Not a full day of logging, so left out of the average." : nil

        /// Newest first, and honest about what didn't fit.
        func section(_ title: String, _ matching: [LogEntry], limit: Int, footnote: String? = nil, line: (LogEntry) -> String) -> Section? {
            guard !matching.isEmpty else { return nil }
            var lines = matching.prefix(limit).map(line)
            if matching.count > limit { lines.append("and \(matching.count - limit) earlier, in Mina") }
            return Section(title: title, lines: lines, footnote: footnote)
        }
        let since = entries.last?.startedAt.map { ", since \(date($0))" } ?? ""
        sections = [
            section("Growth", growth, limit: 10, footnote: "Percentiles use WHO girls' standards and are not a diagnosis.") { entry in
                let percentiles = GrowthStandards.results(for: entry, birthDate: birthDate, calendar: calendar).map(\.label)
                return "\(date(entry.startedAt)): \(([entry.title(unit: unit)] + percentiles).joined(separator: " · "))"
            },
            section("Foods and allergens\(since)", entries.filter { $0.kind == .solid }, limit: 20) { entry in
                let allergens = SolidMetadata.decode(entry.label).allergens
                return "\(moment(entry)): \(entry.title(unit: unit))\(allergens.isEmpty ? "" : " · \(allergens.joined(separator: ", "))")"
            },
            section("Medicine and temperature\(since)", entries.filter { $0.kind == .medicine || $0.kind == .temperature }, limit: 20) { "\(moment($0)): \($0.title(unit: unit))" },
            section("Notes and milestones\(since)", entries.filter { $0.kind == .note || $0.kind == .milestone }, limit: 15) { "\(date($0.startedAt)): \($0.title(unit: unit))" },
        ].compactMap { $0 }
    }

    /// `Format.duration` calls nothing "<1m", which on paper reads as a baby who didn't sleep.
    private static func duration(_ seconds: TimeInterval) -> String { seconds > 0 ? Format.duration(seconds) : blank }
}
