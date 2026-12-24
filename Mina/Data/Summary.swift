import Foundation

/// Rolls a day's entries up into totals, and formats the small pieces of text
/// that those totals turn into. Both are pure value work shared by the app,
/// the widgets and the Siri answers, so every surface counts and phrases a day
/// the same way.

// MARK: Totals

/// Totals for one calendar day. Sleep is clipped to the day, so a nap that
/// crosses midnight counts on both sides, and an ongoing sleep counts up to now.
/// Two phones timing the same nap overlap; those hours count once.
struct DaySummary {
    var foods = 0
    var feeds = 0
    var bottleML = 0.0
    var nursingCount = 0
    var nursingSeconds = 0.0
    var diapers = 0
    var wet = 0
    var dirty = 0
    var sleeps = 0
    var sleepSeconds = 0.0
    var notes = 0
    var pumpedML = 0.0
    var lastFeedAt: Date?
    /// When the log starts to cover this day, if not from its beginning: the
    /// first entry on the day Mina was installed, or now while there is none.
    /// Needs entries from the day before to tell; nil means the whole day.
    var coveredFrom: Date?

    init() {}

    init(entries: [LogEntry], day: Date, now: Date = .now, calendar: Calendar = .current) {
        let start = calendar.startOfDay(for: day)
        // Not start plus a day: where the clocks change at midnight a day can
        // begin at 1 AM, and adding one lands an hour into the next.
        let end = calendar.dateInterval(of: .day, for: day)?.end ?? start.addingTimeInterval(86_400)
        var asleep: [(from: Date, to: Date)] = []
        var began = now
        for entry in entries {
            guard let startedAt = entry.startedAt else { continue }
            if entry.kind.isCounted { began = min(began, startedAt) }
            let inDay = startedAt >= start && startedAt < end
            switch entry.kind {
            case .bottle:
                guard inDay else { continue }
                feeds += 1
                bottleML += entry.amountML
                lastFeedAt = max(lastFeedAt ?? .distantPast, startedAt)
            case .nursing:
                guard inDay else { continue }
                feeds += 1
                nursingCount += 1
                nursingSeconds += max(0, (entry.endedAt ?? now).timeIntervalSince(startedAt))
                lastFeedAt = max(lastFeedAt ?? .distantPast, startedAt)
            case .diaper:
                guard inDay else { continue }
                diapers += 1
                switch entry.diaper {
                case .wet, .none: wet += 1
                case .dirty: dirty += 1
                case .both: wet += 1; dirty += 1
                }
            case .sleep:
                // A wake time still ahead of now is a slip in the editor, not sleep she's had.
                let from = max(startedAt, start), to = min(entry.endedAt ?? now, now, end)
                if to > from { asleep.append((from, to)) }
            case .note:
                guard inDay else { continue }
                notes += 1
            case .pumping:
                guard inDay else { continue }
                pumpedML += entry.amountML
            case .solid:
                if inDay { foods += 1 }
            // The rest are logged and shown as rows, but nothing on any screen
            // counts them, so a day's totals don't carry them.
            case .tummyTime, .growth, .medicine, .bath, .temperature, .milestone, .stash, .vaccine, .checkup:
                continue
            }
        }
        var countedTo = Date.distantPast
        for nap in asleep.sorted(by: { $0.from < $1.from }) {
            if nap.from >= countedTo { sleeps += 1 }
            sleepSeconds += max(0, nap.to.timeIntervalSince(max(nap.from, countedTo)))
            countedTo = max(countedTo, nap.to)
        }
        if began >= start { coveredFrom = began }
    }
}

extension EntryKind {
    /// The kinds a day's totals are made of. Any one of them shows the log was in use.
    var isCounted: Bool { isFeed || self == .diaper || self == .sleep || self == .solid }
}

// MARK: Formatting

enum Format {
    /// "1 feed", "3 feeds", "2 stretches". Pass `plural` when it isn't just an s.
    static func count(_ value: Int, _ singular: String, _ plural: String? = nil) -> String {
        "\(value) \(value == 1 ? singular : plural ?? singular + "s")"
    }

    /// "1h 20m", "45m", "<1m".
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded(.down))
        if minutes < 1 { return "<1m" }
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest)m" }
        return rest == 0 ? "\(hours)h" : "\(hours)h \(rest)m"
    }

    /// "1 hour 20 minutes", "45 minutes", "under a minute": full words for Siri.
    static func spokenDuration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded(.down))
        if minutes < 1 { return "under a minute" }
        let hours = minutes / 60, rest = minutes % 60
        var parts: [String] = []
        if hours > 0 { parts.append(count(hours, "hour")) }
        if rest > 0 { parts.append(count(rest, "minute")) }
        return parts.joined(separator: " ")
    }

    /// "just now", "12 minutes ago", "2 days ago": full words for Siri.
    static func spokenAgo(from date: Date, to now: Date = .now) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "just now" }
        if seconds < 86_400 { return spokenDuration(seconds) + " ago" }
        return count(Int(seconds / 86_400), "day") + " ago"
    }

    /// "just now", "12m ago", "1h 20m ago", "2d ago".
    static func ago(from date: Date, to now: Date = .now) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "just now" }
        if seconds < 86_400 { return duration(seconds) + " ago" }
        let days = Int(seconds / 86_400)
        return "\(days)d ago"
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// "Today", "Yesterday", or "Wed, Sep 10".
    static func dayTitle(_ day: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}
