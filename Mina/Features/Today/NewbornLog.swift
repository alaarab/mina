import Foundation

/// What the Guide asks about a newborn that the day's totals don't tell. It reads the
/// two days of entries Today has already, so it asks the store nothing.
///
/// A log is what somebody wrote down. "Nothing logged" is said as that, and a call to
/// her pediatrician only follows from it where the log shows that they do write it down.
struct NewbornLog {
    private let now: Date
    /// Newest first.
    private let diapers: [(at: Date, kind: DiaperKind)]
    /// Since yesterday: no nursing, and nothing pumped or put by either, so the bottles may be formula. They may hold milk from the freezer too.
    let onlyBottles: Bool

    init(_ entries: [LogEntry], now: Date) {
        self.now = now
        diapers = entries.compactMap { entry in
            guard entry.kind == .diaper, let at = entry.startedAt, at <= now else { return nil }
            return (at, entry.diaper ?? .wet)
        }.sorted { $0.at > $1.at }
        let kinds = Set(entries.map(\.kind))
        onlyBottles = kinds.contains(.bottle) && kinds.isDisjoint(with: [.nursing, .pumping, .stash])
    }

    var lastWet: Date? { diapers.first { $0.kind != .dirty }?.at }

    // MARK: What is worth a call

    /// The day's one message: what `Goals.concern` says, and what else is worth a call, a line each.
    func message(_ goals: [Goal], summary: DaySummary, weight: LoggedWeight? = nil, birthDate: Date? = nil, ageDays: Int?, calendar: Calendar = .current, diaperBefore: () -> Date? = { nil }) -> String? {
        let lines = [Goals.concern(goals, ageDays: ageDays), fewWet(summary, ageDays: ageDays, calendar: calendar), noStool(ageDays: ageDays, diaperBefore: diaperBefore),
                     WeightAdvice.onToday(weight, birthDate: birthDate, now: now, calendar: calendar)].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// Days 4 and 5, which `Goals.concern` leaves out: "3 wet diapers per day can be normal while milk is coming in."
    /// At nine in the evening like the others, in a log that had diapers yesterday and feeds all day.
    private func fewWet(_ summary: DaySummary, ageDays: Int?, calendar: Calendar) -> String? {
        guard let ageDays, (3...4).contains(ageDays), calendar.component(.hour, from: now) >= 21, summary.coveredFrom == nil, summary.wet < 3, summary.feeds >= 4 else { return nil }
        let today = calendar.startOfDay(for: now), yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        guard diapers.filter({ $0.at >= yesterday && $0.at < today }).count >= 2 else { return nil }
        return "\(summary.wet == 0 ? "No wet diapers" : Format.count(summary.wet, "wet diaper")) logged today, day \(ageDays + 1). Fewer than 3 is worth a call to the pediatrician."
    }

    /// "No stool in 24 hours during the first week." Not on the day she is born, and only while diapers are written down day and
    /// night, without eight hours missing: a stool in a diaper nobody logged is the likelier reason otherwise.
    private func noStool(ageDays: Int?, diaperBefore: () -> Date?) -> String? {
        let dayAgo = now.addingTimeInterval(-86_400), recent = diapers.filter { $0.at >= dayAgo }
        guard let ageDays, (1...6).contains(ageDays), !recent.contains(where: { $0.kind != .wet }),
              let before = diapers.first(where: { $0.at < dayAgo })?.at ?? diaperBefore() else { return nil }
        let times = [now] + recent.map(\.at) + [before]
        guard zip(times, times.dropFirst()).allSatisfy({ $0.timeIntervalSince($1) <= 8 * 3600 }) else { return nil }
        return "No dirty diaper logged in over 24 hours. If she really hasn't had one, that is worth a call to the pediatrician in her first week."
    }
}
