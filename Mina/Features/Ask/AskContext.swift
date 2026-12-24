import Foundation

/// Builds the text the on-device model reasons over: her age, the stage
/// guidance, and two weeks of the log. A small model misreads a table and can't
/// do sums, so the averages, the longest stretch and "how long ago" are worked
/// out here and it only has to quote them. Pure, so it's tested.
enum AskContext {
    /// Full days before today: this week, and last week to hold it against.
    static let days = 14

    /// How far back `build` reads. One day more than it reports, so the night
    /// she was already asleep at the first midnight is counted.
    static func start(now: Date = .now) -> Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(days + 1), to: today) ?? today
    }

    /// `entries` is everything from `start` on, plus older growth entries if the
    /// caller has them, in any order.
    static func build(babyName: String, birthDate: Date?, entries: [LogEntry], unit: VolumeUnit, now: Date = .now) -> String {
        let log = entries.filter { ($0.startedAt ?? .distantFuture) <= now }
            .sorted { ($0.startedAt ?? .distantPast) > ($1.startedAt ?? .distantPast) }
        let stage = birthDate.map { Guidance.stage(birthDate: $0, on: now) }
        let ageDays = birthDate.map { ChildAge.days(birthDate: $0, on: now) }

        var lines = ["It is now \(stamp(now)).", "Baby: \(babyName), \(ChildAge.description(birthDate: birthDate, on: now))."]
        if let stage { lines += guide(stage, unit: unit) }
        lines += targets(stage: stage, ageDays: ageDays, weightGrams: log.first { $0.kind == .growth && $0.weightGrams > 0 }?.weightGrams, unit: unit)
        lines += latest(log, unit: unit, now: now)
        lines += estimates(log, stage: stage, ageDays: ageDays, now: now)
        lines += totals(log, unit: unit, now: now)

        func section(_ title: String, _ kinds: Set<EntryKind>?, limit: Int, length: Int) {
            let rows = log.filter { kinds?.contains($0.kind) ?? true }.prefix(limit)
            guard !rows.isEmpty else { return }
            lines.append(title)
            lines += rows.map { "\(stamp($0.startedAt ?? now)): \(text($0, unit: unit, now: now, length: length))" }
        }
        // Medicine has its own few rows: a daily vitamin D would push out last week's fever.
        section("Temperatures, growth, vaccines and visits, newest first:", [.temperature, .growth, .vaccine, .checkup], limit: 8, length: 100)
        section("Medicine, newest first:", [.medicine], limit: 4, length: 100)
        section("Notes and milestones, newest first:", [.note, .milestone], limit: 5, length: 140)
        section("Most recent entries of any kind, newest first:", nil, limit: 8, length: 60)
        return lines.joined(separator: "\n")
    }

    static let instructions = """
    You are a calm, practical helper inside a family infant and toddler tracking app, answering a parent's questions about their own baby's log. \
    Use only the data provided and the stage notes. Be concrete: cite the numbers and days you used. Keep answers under 120 words. \
    Quote the averages and times given; do not work out your own. Today is not over, so never judge today's totals against a whole day. \
    A day with nothing logged means nobody wrote it down, not that nothing happened. \
    Use concerns from the provided age-specific stage notes. Do not apply newborn feeding or diaper thresholds to toddlers. If something looks concerning, say to contact the pediatrician. \
    If the question touches anything under "When to get help", say that first. \
    Never diagnose, never give a medicine dose, and never tell a parent that a symptom can wait. If the data doesn't answer the question, say so.
    """

    /// The last few turns as text, so "and last week?" still lands. Every
    /// question starts a new session: its numbers are then current even if the
    /// other phone logged something since, and a long chat can't outgrow the
    /// model's small window.
    static func history(_ turns: [(question: String, answer: String)]) -> String {
        turns.suffix(3).map { "Parent: \(clip($0.question, to: 200))\nYou: \(clip($0.answer, to: 400))" }.joined(separator: "\n")
    }

    // MARK: Sections

    private static func guide(_ stage: GuideStage, unit: VolumeUnit) -> [String] {
        let help = stage.startMonth == nil ? Guidance.callTheDoctor : Guidance.olderCallTheDoctor
        return [
            "Stage: \(stage.title). Milk feeds: \(stage.expectation.feedsText()); bottle amount: \(stage.expectation.perFeedText(unit: unit)); wet diapers: \(stage.expectation.wetText()); sleep: \(stage.expectation.sleepText()).",
            "Feeding notes: " + stage.feeding.joined(separator: " "),
            "Sleep notes: " + stage.sleep.joined(separator: " "),
            "Watch for: " + stage.watchFor.joined(separator: " "),
            "When to get help: " + help.joined(separator: " "),
        ]
    }

    /// The same targets Today shows, so Ask can't contradict a pediatrician's plan.
    private static func targets(stage: GuideStage?, ageDays: Int?, weightGrams: Double?, unit: VolumeUnit) -> [String] {
        let targets = Goals.targets(for: stage, ageDays: ageDays, weightGrams: weightGrams), custom = Goals.custom()
        let parts = Goal.Kind.allCases.compactMap { kind -> String? in
            guard let target = targets[kind] else { return nil }
            let number = VolumeUnit.trim(target), text: String
            switch kind {
            case .feeds: text = "\(number) milk feeds"
            case .volume: text = "\(VolumeUnit.trim(unit.display(ml: target).rounded())) \(unit.symbol) of milk"
            case .wet: text = "\(number) wet"
            case .dirty: text = "\(number) dirty"
            case .sleep: text = "\(number)h of sleep"
            case .feedGap: text = "no more than \(number)h between feeds"
            }
            return custom[kind] == nil ? text : text + " (set by her parents)"
        }
        return parts.isEmpty ? [] : ["Targets for a whole day: " + parts.joined(separator: ", ") + "."]
    }

    private static func latest(_ log: [LogEntry], unit: VolumeUnit, now: Date) -> [String] {
        func last(_ name: String, _ matches: (LogEntry) -> Bool) -> String? {
            guard let entry = log.first(where: matches), let at = entry.startedAt else { return nil }
            return "\(name): \(text(entry, unit: unit, now: now, length: 60)), \(stamp(at)) (\(Format.ago(from: at, to: now)))."
        }
        var lines = [last("Last milk feed") { $0.kind.isFeed } ?? "No milk feeds logged in the last \(days) days."]
        lines += [last("Last wet diaper") { $0.kind == .diaper && $0.diaper != .dirty },
                  last("Last dirty diaper") { $0.kind == .diaper && ($0.diaper == .dirty || $0.diaper == .both) },
                  last("Last food") { $0.kind == .solid }].compactMap { $0 }
        if let sleep = log.first(where: { $0.kind == .sleep }), let started = sleep.startedAt {
            if let ended = sleep.endedAt {
                lines.append("Awake since \(stamp(ended)) (\(Format.ago(from: ended, to: now))), after sleeping \(Format.duration(ended.timeIntervalSince(started))).")
            } else {
                lines.append("Asleep now, since \(stamp(started)) (\(Format.duration(now.timeIntervalSince(started)))).")
            }
        }
        return lines
    }

    /// What Today predicts, from the same two days, so the two agree.
    private static func estimates(_ log: [LogEntry], stage: GuideStage?, ageDays: Int?, now: Date) -> [String] {
        let calendar = Calendar.current
        let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)) ?? now
        let recent = log.filter { ($0.startedAt ?? .distantPast) >= yesterday }
        var lines: [String] = []
        if let feed = Predictor.nextFeed(feedTimes: recent.filter { $0.kind.isFeed }.compactMap(\.startedAt), stage: stage, now: now) {
            lines.append("Mina's estimate of the next feed: \(stamp(feed.expectedAt)), going by \(feed.basis).")
        }
        if !recent.contains(where: \.isOngoingSleep),
           let nap = Predictor.nextNap(lastWake: recent.filter { $0.kind == .sleep }.compactMap(\.endedAt).max(), ageDays: ageDays, now: now, stage: stage) {
            lines.append("Mina's estimate of the next nap: \(stamp(nap.expectedAt)), a guess from her age.")
        }
        return lines
    }

    private static func totals(_ log: [LogEntry], unit: VolumeUnit, now: Date) -> [String] {
        let stats = TrendMath.stats(entries: log, days: days + 1, now: now)
        guard let today = stats.last, let first = stats.firstIndex(where: hasEntries) else {
            return ["Nothing has been logged in the last \(days) days."]
        }
        let full = stats.dropLast()
        var lines = ["Daily totals, oldest first:"]
        lines += stats[first...].dropLast().map { "\(day($0.day)): \(hasEntries($0) ? row($0, unit: unit) : "nothing logged")" }
        lines.append("Today so far, \(day(today.day)): \(hasEntries(today) ? row(today, unit: unit) : "nothing logged yet")")
        if let average = average(full.suffix(7), unit: unit) { lines.append("This week, the 7 full days before today: \(average)") }
        if let average = average(full.dropLast(7), unit: unit) { lines.append("Last week, the 7 days before those: \(average)") }
        if let longest = stats.suffix(8).filter({ $0.longestSleep > 0 }).max(by: { $0.longestSleep < $1.longestSleep }) {
            lines.append("Longest single sleep in that week and today: \(Format.duration(longest.longestSleep)), starting \(day(longest.day)).")
        }
        if stats.contains(where: { $0.summary.nursingCount > 0 }) {
            lines.append("Nursing has no measured amount, so bottle totals are not all the milk she had.")
        }
        return lines
    }

    // MARK: Wording

    private static func hasEntries(_ stat: DayStat) -> Bool {
        let s = stat.summary
        return s.feeds + s.foods + s.diapers > 0 || s.sleepSeconds > 0
    }

    private static func row(_ stat: DayStat, unit: VolumeUnit) -> String {
        let s = stat.summary
        var parts = [Format.count(s.feeds, "milk feed")]
        if s.bottleML > 0 { parts.append("\(unit.format(ml: s.bottleML)) by bottle") }
        if s.nursingCount > 0 { parts.append("nursed \(Format.duration(s.nursingSeconds))") }
        if s.foods > 0 { parts.append(Format.count(s.foods, "food entry", "food entries")) }
        parts.append("\(s.wet) wet, \(s.dirty) dirty")
        if s.sleepSeconds > 0 { parts.append("slept \(Format.duration(s.sleepSeconds))" + (stat.longestSleep > 0 ? " (longest \(Format.duration(stat.longestSleep)))" : "")) }
        else { parts.append("no sleep logged") }
        return parts.joined(separator: ", ")
    }

    /// Only days with entries count, and only days with sleep count for sleep:
    /// a skipped day would otherwise read as a day she didn't eat.
    private static func average(_ stats: ArraySlice<DayStat>, unit: VolumeUnit) -> String? {
        let logged = stats.filter(hasEntries).map(\.summary)
        guard !logged.isEmpty else { return nil }
        func mean(_ value: (DaySummary) -> Double) -> Double { TrendMath.average(logged.map(value)) }
        func number(_ value: Double) -> String { VolumeUnit.trim((value * 10).rounded() / 10) }
        var parts = ["\(number(mean { Double($0.feeds) })) milk feeds"]
        let bottle = mean(\.bottleML)
        if bottle > 0 { parts.append("\(unit.format(ml: bottle)) by bottle") }
        parts.append("\(number(mean { Double($0.wet) })) wet, \(number(mean { Double($0.dirty) })) dirty")
        let slept = logged.filter { $0.sleepSeconds > 0 }
        if !slept.isEmpty {
            let over = slept.count < logged.count ? " over the \(Format.count(slept.count, "day")) with sleep logged" : ""
            parts.append("\(Format.duration(TrendMath.average(slept.map(\.sleepSeconds)))) of sleep\(over)")
        }
        return "average a day \(parts.joined(separator: ", ")) (\(logged.count) of \(stats.count) days have entries)."
    }

    /// An entry as Today titles it, with the allergens or the note under it.
    private static func text(_ entry: LogEntry, unit: VolumeUnit, now: Date, length: Int) -> String {
        var parts = [entry.title(unit: unit, now: now)]
        let allergens = entry.kind == .solid ? SolidMetadata.decode(entry.label).allergens : []
        if !allergens.isEmpty { parts.append("allergens: " + allergens.joined(separator: ", ")) }
        if entry.kind != .note, let note = entry.note, !note.isEmpty { parts.append(note) }
        return clip(parts.joined(separator: "; "), to: length)
    }

    /// One line, cut to length: a pasted page of notes would fill the model's window.
    private static func clip(_ text: String, to limit: Int) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.count > limit ? line.prefix(limit) + "…" : line
    }

    private static func day(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
    private static func stamp(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute()) }
}
