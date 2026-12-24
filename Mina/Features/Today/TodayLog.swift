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
        // One nobody ended still counts up to the next, as in every other total.
        let leftover = NSPredicate(format: "kindRaw == %@ AND startedAt >= %@ AND endedAt == nil", EntryKind.sleep.rawValue, dayBefore as NSDate)
        let request = LogEntry.request()
        request.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSPredicate(format: "baby == %@", baby),
            NSCompoundPredicate(orPredicateWithSubpredicates: [shown, overnight, leftover]),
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

    /// When she'll want feeding next, from the feeds the alarm and the reminder
    /// go by. The two days on Today can hold too few to tell her rhythm.
    static func nextFeed(for baby: Baby, now: Date, logbook: Logbook = .shared, in context: NSManagedObjectContext) -> FeedPrediction? {
        Predictor.nextFeed(feedTimes: logbook.recentFeedTimes(for: baby, in: context), stage: baby.guideStage(on: now), now: now)
    }

    static func firstDay(now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -1, to: today).map { calendar.startOfDay(for: $0) } ?? today
    }

    /// The timer of this kind going right now. One nobody has stopped for a day
    /// was forgotten: the widgets, the Watch and Siri don't call that asleep,
    /// and Today shouldn't either.
    static func running(_ kind: EntryKind, in entries: [LogEntry], now: Date) -> LogEntry? {
        guard let timer = OpenTimers.running(kind, in: entries), let start = timer.startedAt else { return nil }
        return now.timeIntervalSince(start) > OpenTimers.forgottenAfter ? nil : timer
    }

    /// Whether to say who's on. With one phone there is nobody to hand off to.
    /// A second one doesn't need a share: both can use the same iCloud account.
    /// Somebody on, or on the plan, always shows, or nobody could change it.
    static func showsWhoIsOn(for baby: Baby, entries: [LogEntry], isShared: Bool) -> Bool {
        isShared || baby.onDutyDeviceID != nil || !Shifts.blocks(for: baby).isEmpty || entries.contains(where: \.isFromPartner)
    }
}

extension Logbook {
    /// Whether a sleep could still be going on: it started within a day, and
    /// she hasn't slept since. Taking the end off any other would not put her
    /// back to sleep, only lose how long that sleep was.
    func canStillBeAsleep(_ entry: LogEntry, now: Date = .now) -> Bool {
        guard entry.kind == .sleep, let start = entry.startedAt, let baby = entry.baby, let context = entry.managedObjectContext else { return false }
        guard entry.endedAt != nil else { return entry.isRunning(at: now) }
        guard now.timeIntervalSince(start) < Self.forgottenAfter else { return false }
        return !entries(for: baby, from: start, in: context).contains { $0.kind == .sleep && $0 != entry }
    }
}

extension EntryDraft {
    /// What the editor shows, and whether it is the timer going right now. No
    /// end alone doesn't make it one: "Mina nursed" said to 1.1.1 has none, nor
    /// does a timer the other phone left open. Those get the end their row and
    /// the totals go by. Save writes what differs from this draft, so a note
    /// leaves the entry's own end as it was.
    static func opening(_ entry: LogEntry, now: Date = .now) -> (draft: EntryDraft, isRunning: Bool) {
        var draft = EntryDraft(entry: entry)
        let isRunning = entry.isRunning(at: now)
        if draft.endedAt == nil, !isRunning, draft.kind == .sleep || draft.kind == .nursing {
            draft.endedAt = draft.startedAt.addingTimeInterval(entry.duration(now: now) ?? 0)
        }
        return (draft, isRunning)
    }
}
