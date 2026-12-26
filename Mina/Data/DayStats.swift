import Foundation

/// A row per day, and what a typical one looks like. Trends, the pediatrician's
/// report, Ask and the Sunday digest all read these, so they agree on which
/// days are fit to average.

/// One day's totals.
struct DayStat: Identifiable {
    let day: Date
    let summary: DaySummary
    /// The longest finished stretch of sleep that began this day. All of it, so a
    /// night from 9 PM can be more than the day's own sleep. One still running, or
    /// that nobody ended, has no length to go by.
    let longestSleep: TimeInterval
    /// The log covers the whole day: something was logged on it, it's over, and
    /// logging was already under way when it began. The evening the app was
    /// installed and today so far are not a day's worth of feeds. Nor is one
    /// that was half over when logging was picked up again, after a day nobody
    /// logged. From the morning on it counts: it has most of a day.
    let isFull: Bool
    /// Zero when none was logged. That is a day nobody wrote it down, not one
    /// without any, so nothing should draw or average it as none.
    let tummySeconds: TimeInterval
    var id: Date { day }
}

enum TrendMath {
    /// The last `days` days, oldest first, today included.
    static func stats(entries: [LogEntry], days: Int, now: Date = .now, calendar: Calendar = .current) -> [DayStat] {
        guard let start = calendar.date(byAdding: .day, value: 1 - days, to: calendar.startOfDay(for: now)) else { return [] }
        return stats(entries: entries, from: start, days: days, now: now, calendar: calendar)
    }

    /// `days` days from `start`, oldest first. Pass entries reaching back a day
    /// further, for the sleep that runs into the first one.
    static func stats(entries: [LogEntry], from start: Date, days: Int, now: Date = .now, calendar: Calendar = .current) -> [DayStat] {
        let dated = entries.compactMap { entry in entry.startedAt.map { (at: $0, entry: entry) } }.sorted { $0.at < $1.at }
        let began = dated.first { $0.entry.kind.isCounted }?.at ?? .distantFuture
        func index(of date: Date) -> Int {
            var low = 0, high = dated.count
            while low < high {
                let middle = (low + high) / 2
                if dated[middle].at < date { low = middle + 1 } else { high = middle }
            }
            return low
        }
        return (0..<days).compactMap { offset -> DayStat? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: start),
                  let day = calendar.dateInterval(of: .day, for: date),
                  let next = calendar.dateInterval(of: .day, for: day.end) else { return nil }
            // A day's own entries and those within a day of it, for the sleep
            // that crosses midnight. Reading the whole log once per day would
            // make a longer chart cost its length squared.
            let previous = calendar.startOfDay(for: day.start.addingTimeInterval(-1))
            let through = max(next.end, day.end.addingTimeInterval(OpenTimers.forgottenAfter))
            let nearby = dated[index(of: previous)..<index(of: through)].map(\.entry)
            let all = dated[index(of: day.start)..<index(of: day.end)].map(\.entry)
            let onDay = all.filter(\.kind.isCounted)
            let longest = stretches(in: nearby, now: now).filter { $0.from >= day.start && $0.from < day.end }.map { $0.to.timeIntervalSince($0.from) }.max() ?? 0
            let summary = DaySummary(entries: nearby, day: day.start, now: now, calendar: calendar)
            let isCovered = began < day.start && summary.coveredFrom ?? day.start < day.start.addingTimeInterval(day.duration / 2)
            return DayStat(day: day.start, summary: summary,
                           longestSleep: longest, isFull: !onDay.isEmpty && isCovered && day.end <= now,
                           tummySeconds: all.filter { $0.kind == .tummyTime }.compactMap { $0.duration(now: now) }.reduce(0, +))
        }
    }

    /// The finished sleeps among `entries`, which come oldest first, by the rule `DaySummary`
    /// counts stretches by: two that overlap or touch are one, timed on two phones, and what
    /// is still ahead of now isn't sleep she's had.
    private static func stretches(in entries: [LogEntry], now: Date) -> [(from: Date, to: Date)] {
        entries.reduce(into: []) { found, nap in
            guard nap.kind == .sleep, let from = nap.startedAt, let to = nap.endedAt.map({ min($0, now) }), to > from else { return }
            if let last = found.last, from <= last.to { found[found.count - 1].to = max(last.to, to) } else { found.append((from, to)) }
        }
    }

    static func average(_ values: [Double]) -> Double {
        values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }
}

/// A typical day, from the full days among `stats` and no others.
struct DayAverages {
    let days: Int
    let feeds: Double
    let foods: Double
    let bottleML: Double
    let nursingSeconds: Double
    /// Over the days that have any, as sleep is: on a day without, whoever was
    /// on wrote none down. Where that is only ever the dirty ones, there are
    /// days without one, and those count.
    let diapers: Double
    let wet: Double
    let dirty: Double
    let diaperDays: Int
    /// Over the days that have any sleep: a day without is one nobody timed.
    let sleepSeconds: Double
    let sleepDays: Int

    init(_ stats: [DayStat]) {
        let full = stats.filter(\.isFull).map(\.summary)
        days = full.count
        feeds = TrendMath.average(full.map { Double($0.feeds) })
        foods = TrendMath.average(full.map { Double($0.foods) })
        bottleML = TrendMath.average(full.map(\.bottleML))
        nursingSeconds = TrendMath.average(full.map(\.nursingSeconds))
        let changed = full.contains { $0.wet > 0 } ? full.filter { $0.diapers > 0 } : full
        diapers = TrendMath.average(changed.map { Double($0.diapers) })
        wet = TrendMath.average(changed.map { Double($0.wet) })
        dirty = TrendMath.average(changed.map { Double($0.dirty) })
        diaperDays = changed.count
        let slept = full.map(\.sleepSeconds).filter { $0 > 0 }
        sleepSeconds = TrendMath.average(slept)
        sleepDays = slept.count
    }

    /// For a page that says how many days its averages are over, when that isn't true of sleep.
    var sleepNote: String? {
        sleepDays > 0 && sleepDays < days ? "Sleep is averaged over the \(Format.count(sleepDays, "day")) with any logged." : nil
    }

    var diaperNote: String? {
        diaperDays < days ? "Diapers are averaged over the \(Format.count(diaperDays, "day")) with any logged." : nil
    }
}
