import CoreData
import Foundation

/// What Today works out from its entries, apart from the views so it can be
/// tested.
enum TodayLog {
    /// Yesterday and today, with the sleep that ran in from the evening before:
    /// without it, yesterday's total would start when she woke up.
    static func request(for baby: Baby, now: Date, calendar: Calendar = .current) -> NSFetchRequest<LogEntry> {
        let yesterday = firstDay(now: now, calendar: calendar)
        let dayBefore = calendar.date(byAdding: .day, value: -1, to: yesterday) ?? yesterday
        let shown = NSPredicate(format: "startedAt >= %@", yesterday as NSDate)
        let overnight = NSPredicate(format: "kindRaw == %@ AND startedAt >= %@ AND endedAt > %@", EntryKind.sleep.rawValue, dayBefore as NSDate, yesterday as NSDate)
        let request = LogEntry.request()
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSPredicate(format: "baby == %@", baby),
            NSCompoundPredicate(orPredicateWithSubpredicates: [shown, overnight]),
        ])
        return request
    }

    /// The timeline, newest day first. A night's sleep is a row on the day it
    /// began and counts toward both, as in Calendar and the tiles above.
    static func days(_ entries: [LogEntry], now: Date, calendar: Calendar = .current) -> [(day: Date, entries: [LogEntry], summary: DaySummary)] {
        let first = firstDay(now: now, calendar: calendar)
        return DayGrouping.days(entries, missing: now, calendar: calendar)
            .filter { $0.day >= first }
            .map { ($0.day, $0.entries, DaySummary(entries: entries, day: $0.day, now: now, calendar: calendar)) }
    }

    private static func firstDay(now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -1, to: today).map { calendar.startOfDay(for: $0) } ?? today
    }

    /// The timer of this kind going right now, from entries newest first. The
    /// widgets, the Watch and Siri ask `Logbook`, and Today has to agree with
    /// them: an open sleep behind a newer one is a leftover from the other
    /// phone, and nursing without a side log was never a timer.
    static func running(_ kind: EntryKind, in entries: [LogEntry]) -> LogEntry? {
        guard let newest = entries.first(where: { $0.kind == kind }) else { return nil }
        // Same start on both phones: the one that has ended wins.
        let twins = entries.filter { $0.kind == kind && $0.startedAt == newest.startedAt }
        guard twins.allSatisfy({ $0.endedAt == nil }) else { return nil }
        return kind == .nursing && !(newest.label ?? "").contains(":") ? nil : newest
    }
}

extension Logbook {
    /// Whether a sleep could still be going on: it started within a day, and
    /// she hasn't slept since. Taking the end off any other would not put her
    /// back to sleep, only lose how long that sleep was.
    func canStillBeAsleep(_ entry: LogEntry, now: Date = .now) -> Bool {
        guard entry.kind == .sleep, let start = entry.startedAt, let baby = entry.baby, let context = entry.managedObjectContext else { return false }
        guard entry.endedAt != nil else { return true }
        guard now.timeIntervalSince(start) < Self.forgottenAfter else { return false }
        return !entries(for: baby, from: start, in: context).contains { $0.kind == .sleep && $0 != entry }
    }
}
