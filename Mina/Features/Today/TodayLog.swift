import CoreData
import Foundation

/// What Today works out from its entries, apart from the views so it can be
/// tested.
enum TodayLog {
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
