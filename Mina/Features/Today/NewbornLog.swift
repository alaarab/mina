import Foundation

/// What the Guide asks about a newborn that the day's totals don't tell. It reads the
/// two days of entries Today has already, so it asks the store nothing.
///
/// A log is what somebody wrote down. "Nothing logged" is said as that, and a call to
/// her pediatrician only follows from it where the log shows that they do write it down.
struct NewbornLog {
    /// Newest first.
    private let diapers: [(at: Date, kind: DiaperKind)]

    init(_ entries: [LogEntry], now: Date) {
        diapers = entries.compactMap { entry in
            guard entry.kind == .diaper, let at = entry.startedAt, at <= now else { return nil }
            return (at, entry.diaper ?? .wet)
        }.sorted { $0.at > $1.at }
    }

    var lastWet: Date? { diapers.first { $0.kind != .dirty }?.at }
}
