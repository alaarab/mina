import CoreData
import Foundation

/// What the log knows about right now, under the Guide's lines on crying: when she last ate and slept, and a
/// temperature from today, are what a parent looks up first. Those lines answer instead of the model, which had
/// the log, so "Why is she so fussy tonight?" was answered without it.
///
/// Only what is logged, and never which of them it is. Pure, so it's tested.
enum AskLatest {
    struct Found: Equatable {
        let line: String
        /// The same in full words, for VoiceOver and the speaker.
        let spoken: String
        /// What the Guide says about a temperature from today, as where it was typed.
        let advice: String?
    }

    /// Far enough back for all of it.
    static func start(now: Date = .now) -> Date { now.addingTimeInterval(-2 * day) }

    /// Not beside what a parent does who can't take any more, or why she cries when they leave.
    static func isFor(_ question: String, answers: [AskQuestions.Answer]) -> Bool {
        let asked = AskWords.read(question)
        guard AskPatterns.matches(crying, in: asked), !AskPatterns.matches(AskQuestions.forTheLog, in: asked) else { return false }
        return answers.isEmpty || answers.contains { $0.title == ParentQuestions.calming.title || $0.title == AskAtHerAge.title }
    }

    /// `entries` from `start` on, in any order. `name` says whose log it is, where it could be another child's.
    static func find(in entries: [LogEntry], name: String? = nil, birthDate: Date?, now: Date = .now) -> Found? {
        // The other phone's clock can be a few minutes ahead. A bottle dated tomorrow wasn't "just now".
        let log = entries.filter { ($0.startedAt ?? .distantFuture) <= now.addingTimeInterval(ahead) }
            .sorted { ($0.startedAt ?? .distantPast) > ($1.startedAt ?? .distantPast) }
        // Older than a day, it is the last one somebody wrote down.
        func lately(_ date: Date?) -> Date? { date.flatMap { now.timeIntervalSince($0) < day ? $0 : nil } }

        var facts: [(shown: String, spoken: String)] = []
        func add(_ what: (shown: String, spoken: String), at date: Date) {
            let time = Format.time(date)
            facts.append(("\(what.shown) \(time) (\(Format.ago(from: date, to: now)))", "\(what.spoken) \(time), \(Format.spokenAgo(from: date, to: now))"))
        }

        let milk = lately(log.first { $0.kind.isFeed }?.startedAt)
        if let milk { add(("last milk feed at", "last milk feed at"), at: milk) }
        if let food = lately(log.first { $0.kind == .solid }?.startedAt), food > milk ?? .distantPast { add(("last food at", "last food at"), at: food) }

        if let since = OpenTimers.running(.sleep, in: log)?.startedAt {
            // Nobody stopped an older one, so nobody knows when she woke.
            if lately(since) != nil { facts.append(("sleep timer running since \(Format.time(since))", "sleep timer running since \(Format.time(since))")) }
        } else if let sleep = log.first(where: { $0.kind == .sleep && $0.endedAt != nil }), let fell = sleep.startedAt, let woke = lately(sleep.endedAt), woke > fell, woke <= now.addingTimeInterval(ahead) {
            let slept = woke.timeIntervalSince(fell)
            add(("slept \(Format.duration(slept)) until", "slept \(Format.spokenDuration(slept)) until"), at: woke)
        }

        // Today's, and last night's: at ten past midnight the fever of ten to twelve is not yesterday's.
        func isRecent(_ date: Date) -> Bool { Calendar.current.isDate(date, inSameDayAs: now) || now.timeIntervalSince(date) < day / 2 }
        let readings = log.filter { $0.kind == .temperature && $0.temperatureC > 0 && isRecent($0.startedAt ?? .distantPast) }
        // The highest the Guide has a line for, or the one too low for a newborn.
        let told = readings.filter { advice($0, birthDate: birthDate, now: now) != nil }.max { $0.temperatureC < $1.temperatureC }
        if let last = readings.first {
            var text = "temperature \(reading(last))"
            // 98.6 two hours after a fever: it was one today all the same.
            if let told, told !== last, told.temperatureC != last.temperatureC { text += ", and \(reading(told))" }
            facts.append((text, text))
        }
        guard !facts.isEmpty else { return nil }
        let from = "From \(name.map { "\($0)'s" } ?? "the") log at \(Format.time(now)): "
        return Found(line: from + facts.map(\.shown).joined(separator: "; ") + ".", spoken: from + facts.map(\.spoken).joined(separator: "; ") + ".",
                     advice: told.flatMap { advice($0, birthDate: birthDate, now: now) })
    }

    /// Every pattern below, to have it ready before the first question.
    static var patterns: [String] { [crying] }

    private static let crying = #"\b(cr(y|ies|ying)|fuss(y|ing|es)?|fussier|scream(s|ing)?|cranky|unsettled|upset|calm|sooth(e|es|ing)|settle|witching hour)\b"#
    private static let day: TimeInterval = 86_400
    private static let ahead: TimeInterval = 600

    private static func reading(_ entry: LogEntry) -> String { "\(Measure.temperature(celsius: entry.temperatureC)) at \(Format.time(entry.startedAt ?? .now))" }

    private static func advice(_ entry: LogEntry, birthDate: Date?, now: Date) -> String? {
        TemperatureAdvice.text(typed: EntryInput.reading(celsius: entry.temperatureC, imperial: Prefs.bodyUnit.isImperial), birthDate: birthDate, on: now)
    }
}
