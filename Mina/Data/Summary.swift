import Foundation

/// Rolls a day's entries up into totals, and formats the small pieces of text
/// that those totals turn into. Both are pure value work shared by the app,
/// the widgets and the Siri answers, so every surface counts and phrases a day
/// the same way.

// MARK: Totals

/// Totals for one calendar day. Sleep is clipped to the day, so a nap that
/// crosses midnight counts on both sides, and an ongoing sleep counts up to now.
/// Two phones timing the same nap overlap; those hours count once. A timer
/// nobody ended counts only as far as `OpenTimers` can vouch for it.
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
    /// first entry on the day Mina was installed, or on the first one back after
    /// a day nobody logged; now while there is none. Needs entries from the day
    /// before to tell, and looks no further back, since some screens fetch no
    /// more than that. Nil means the whole day.
    var coveredFrom: Date?

    init() {}

    init(entries: [LogEntry], day: Date, now: Date = .now, calendar: Calendar = .current) {
        let start = calendar.startOfDay(for: day)
        // Not start plus a day: where the clocks change at midnight a day can
        // begin at 1 AM, and adding one lands an hour into the next.
        let end = calendar.dateInterval(of: .day, for: day)?.end ?? start.addingTimeInterval(86_400)
        self.init(entries: entries, from: start, to: end, now: now, calendar: calendar)
    }

    /// The same for any other stretch of time, such as a night the other parent was on.
    init(entries: [LogEntry], from start: Date, to end: Date, now: Date = .now, calendar: Calendar = .current) {
        let day = calendar.startOfDay(for: start)
        let dayBefore = calendar.date(byAdding: .day, value: -1, to: day).map(calendar.startOfDay(for:)) ?? day
        var asleep: [(from: Date, to: Date)] = []
        var began = now
        for entry in entries {
            guard let startedAt = entry.startedAt else { continue }
            if entry.kind.isCounted, startedAt >= dayBefore { began = min(began, startedAt) }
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
                nursingSeconds += max(0, OpenTimers.end(of: entry, in: entries, now: now).timeIntervalSince(startedAt))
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
                // Only the days it began and ended on: of one for more than a day, which was a
                // timer nobody stopped, Today had the rest and no other screen reads that far back.
                guard startedAt >= dayBefore else { continue }
                // A wake time still ahead of now is a slip in the editor, not sleep she's had.
                let from = max(startedAt, start), to = min(OpenTimers.end(of: entry, in: entries, now: now), now, end)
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
            // One that starts the moment another stops is the same stretch, timed on two phones.
            if nap.from > countedTo { sleeps += 1 }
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

// MARK: Open timers

/// Sleeps and nursing sessions with no end. Only the newest of its kind can be
/// running; two phones that were both offline, or a tap nobody followed up,
/// leave others behind it. These are the rules `Logbook` stops timers by, so
/// tapping "Woke up" never makes a total jump.
enum OpenTimers {
    /// A timer still open after this long was forgotten, not left running.
    static let forgottenAfter: TimeInterval = 24 * 3600

    /// A nursing timer's side log, "left:1780000000|right:1780000480", as values.
    static func sideLog(of entry: LogEntry) -> [(side: NursingSide, since: Date)] {
        (entry.label ?? "").split(separator: "|").compactMap { part in
            let bits = part.split(separator: ":")
            guard bits.count == 2, let side = NursingSide(rawValue: String(bits[0])),
                  let stamp = Double(bits[1]), stamp.isFinite, (0..<4_102_444_800).contains(stamp) else { return nil } // 1970 to 2100
            return (side, Date(timeIntervalSince1970: stamp))
        }
    }

    /// The one going right now, if there is one.
    static func running(_ kind: EntryKind, in entries: [LogEntry]) -> LogEntry? {
        var newest: LogEntry?
        for entry in entries where entry.kind == kind {
            guard let start = entry.startedAt else { continue }
            // Same start on both phones: the one that has ended wins.
            if let best = newest?.startedAt, start < best || (start == best && entry.endedAt == nil) { continue }
            newest = entry
        }
        guard let newest, newest.endedAt == nil else { return nil }
        // Nursing with no side log was logged as over, just without a length.
        return kind == .nursing && sideLog(of: newest).isEmpty ? nil : newest
    }

    /// When a sleep or nursing entry ended, as far as anyone can tell: now for
    /// the running one, the start of the next one for a leftover, and what was
    /// recorded when neither is believable.
    static func end(of entry: LogEntry, in entries: [LogEntry], now: Date) -> Date {
        if let endedAt = entry.endedAt { return endedAt }
        let start = entry.startedAt ?? now
        var recorded = start
        if entry.kind == .nursing {
            guard let lastSwitch = sideLog(of: entry).last?.since else { return start }
            recorded = max(start, lastSwitch)
        }
        if entry === running(entry.kind, in: entries) { return now.timeIntervalSince(start) > forgottenAfter ? recorded : now }
        let next = entries.filter { $0 !== entry && $0.kind == entry.kind }.compactMap(\.startedAt).filter { $0 >= start }.min()
        let longest: TimeInterval = entry.kind == .sleep ? 16 * 3600 : 2 * 3600
        guard let next, next.timeIntervalSince(start) <= longest else { return recorded }
        return max(recorded, min(next, now))
    }
}

// MARK: Formatting

enum Format {
    /// "1 feed", "3 feeds", "2 stretches". Pass `plural` when it isn't just an s.
    static func count(_ value: Int, _ singular: String, _ plural: String? = nil) -> String {
        "\(value) \(value == 1 ? singular : plural ?? singular + "s")"
    }

    /// "1h 20m", "45m", "<1m".
    static func duration(_ seconds: TimeInterval) -> String {
        guard let minutes = Int(exactly: (seconds / 60).rounded(.down)), minutes > 0 else { return "<1m" }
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

    /// The same for an hour that is no particular day's: "2:15 PM", or "14:15".
    static func time(hour: Int, minute: Int = 0) -> String {
        time(Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: .now) ?? .now)
    }

    /// "Today", "Yesterday", or "Wed, Sep 10".
    static func dayTitle(_ day: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: yesterday) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}
