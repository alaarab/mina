import Foundation

/// A sleep longer than she can well have slept in one go: most likely a timer
/// that ran on after she woke, or a wake time typed with PM for AM. It stays as
/// it was logged, and in every total. The screens that show one say so and lead
/// to it: only her parents know when she woke.
struct LongSleep {
    let entry: LogEntry
    let start: Date
    let end: Date
    let isRunning: Bool

    var length: TimeInterval { end.timeIntervalSince(start) }

    /// Longer than this in one go. No page names a longest stretch, so where the
    /// line is drawn is Mina's own reading of these.
    ///
    /// Under 3 months, 10 hours. The AAP, on newborns: "a good sleeper is a child
    /// who wakes up frequently but can get himself back to sleep. It is not a
    /// child who sleeps without waking for 10 hours at night."
    /// https://www.healthychildren.org/English/ages-stages/baby/sleep/Pages/Sleeping-Through-the-Night.aspx
    ///
    /// After that, 14 hours: nights of 12 happen. The AASM's ranges are for a
    /// whole day, naps included, and more than 14 in one go is all of the day's
    /// sleep from the first birthday on (11 to 14 hours, then 10 to 13), and
    /// leaves a baby (12 to 16) under two for her naps. Also without a birthday.
    /// https://aasm.org/recharge-with-sleep-pediatric-sleep-recommendations-promoting-optimal-health/
    static func limit(birthDate: Date?, on day: Date, calendar: Calendar = .current) -> TimeInterval {
        guard let birthDate, ChildAge.days(birthDate: birthDate, on: day, calendar: calendar) < 91 else { return 14 * 3600 }
        return 10 * 3600
    }

    /// The ones that reach past `day`, the longest first, as far as each counts
    /// in the totals. `entries` need every sleep since the one before `day`.
    static func find(in entries: [LogEntry], birthDate: Date?, from day: Date, answered: String = "", now: Date, calendar: Calendar = .current) -> [LongSleep] {
        // One from before that counts in no total of `day`; see `DaySummary`.
        let dayBefore = calendar.date(byAdding: .day, value: -1, to: day).map(calendar.startOfDay(for:)) ?? day
        return entries.compactMap { entry -> LongSleep? in
            guard entry.kind == .sleep, let start = entry.startedAt, start >= dayBefore else { return nil }
            let end = OpenTimers.end(of: entry, in: entries, now: now)
            guard end > day, end.timeIntervalSince(start) > limit(birthDate: birthDate, on: start, calendar: calendar) else { return nil }
            return LongSleep(entry: entry, start: start, end: end, isRunning: entry.endedAt == nil && end == now)
        }
        .filter { sleep in !(sleep.id.map(answered.contains) ?? false) }
        .sorted { $0.length > $1.length }
    }

    // MARK: "She did sleep that long"

    static let answeredKey = "longSleeps.right"

    /// What an answer is remembered by: made any longer, it is asked about again.
    /// Nil while it runs, which only "Woke up" can settle.
    var id: String? { isRunning ? nil : entry.id.map { "\($0.uuidString)+\(Int(length / 60))" } }

    // MARK: Words

    /// What Siri says after a day's total that one is in, or "".
    static func spoken(in entries: [LogEntry], birthDate: Date?, from day: Date, to end: Date, now: Date, calendar: Calendar = .current) -> String {
        let answered = Prefs.defaults.string(forKey: answeredKey) ?? ""
        guard let sleep = find(in: entries, birthDate: birthDate, from: day, answered: answered, now: now, calendar: calendar).first(where: { $0.start < end }) else { return "" }
        return " One sleep of \(Format.spokenDuration(sleep.length)) is very long. If she woke sooner, that total is too much, and you can set when she woke in Mina."
    }

    var title: String { "\(Format.duration(length)) is very long for one sleep" }

    func detail(canEdit: Bool, now: Date) -> String {
        let began = "\(Format.dayTitle(start, now: now)), \(Format.time(start))"
        return (isRunning ? "\(began), and still running. If she has woken since" : "\(began) to \(Format.time(end)). If she woke sooner")
            + ", the total counts too much." + (canEdit ? " Tap to set when she woke." : "")
    }
}
