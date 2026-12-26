import Foundation

/// Two guesses the Today screen makes out loud: when she'll want feeding next,
/// and when her nap window opens. Both are pure functions over the log and an
/// age, with no Core Data in sight, so they're tested directly.

struct FeedPrediction: Equatable {
    let expectedAt: Date
    let interval: TimeInterval
    /// "her last 8 feeds" or "typical at 3 weeks".
    let basis: String
}

struct NapPrediction: Equatable {
    let expectedAt: Date
    let wakeWindow: TimeInterval
}

/// Learns her rhythm from the log and falls back to age norms until there's
/// enough of it. Pure functions, so they're tested directly.
enum Predictor {
    /// Feeds from longer than this before the latest one are an earlier rhythm.
    /// A log picked up again at four months must not space her feeds, and ring
    /// the alarm, the way it did when she was a newborn.
    private static let rhythmSpan: TimeInterval = 3 * 86_400
    private static let longestInterval: TimeInterval = 6 * 3600

    static func longestGap(stage: GuideStage?, isUnderBirthWeight: @autoclosure () -> Bool) -> TimeInterval {
        if let stage, stage.expectation.feedsPerDay != nil, stage.ageDays.upperBound < 14 || isUnderBirthWeight() {
            return Goals.wakeAfterHours * 3600
        }
        return longestInterval
    }

    /// Nil once the guess is spent. When a whole further interval has gone by
    /// the feed after it was due too, so the likelier story is one nobody
    /// logged. The time since her last feed, which is a fact, says it better.
    ///
    /// Feed start times, newest first.
    ///
    /// Never later than the Guide wakes her in her first two weeks: "Keep waking her if she goes past 4 hours, until
    /// she's regained her birth weight." The alarm can follow this, and a sleepy baby's own rhythm was every 5 or 6.
    /// After those weeks it goes on while `isUnderBirthWeight`, from `Goals`, says that she hasn't: Today says to wake
    /// her then. That is only asked when it matters, as it looks up her weights.
    static func nextFeed(feedTimes: [Date], stage: GuideStage?, isUnderBirthWeight: @autoclosure () -> Bool = false, now: Date = .now) -> FeedPrediction? {
        guard let last = feedTimes.first, var (interval, basis) = rhythm(feedTimes: feedTimes, last: last, stage: stage) else { return nil }
        if interval > Goals.wakeAfterHours * 3600, interval > longestGap(stage: stage, isUnderBirthWeight: isUnderBirthWeight()) {
            (interval, basis) = (Goals.wakeAfterHours * 3600, "the Guide for newborns")
        }
        guard now < last.addingTimeInterval(2 * interval) else { return nil }
        return FeedPrediction(expectedAt: last.addingTimeInterval(interval), interval: interval, basis: basis)
    }

    private static func rhythm(feedTimes: [Date], last: Date, stage: GuideStage?) -> (interval: TimeInterval, basis: String)? {
        let recent = Array(feedTimes.prefix(9).filter { last.timeIntervalSince($0) <= rhythmSpan })
        var intervals: [TimeInterval] = []
        for index in 0..<(recent.count - 1) {
            let gap = recent[index].timeIntervalSince(recent[index + 1])
            if gap >= 20 * 60, gap <= longestInterval { intervals.append(gap) }
        }
        if intervals.count >= 3 {
            let sorted = intervals.sorted()
            let median = sorted.count % 2 == 0
                ? (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
                : sorted[sorted.count / 2]
            return (median, "her last \(intervals.count + 1) feeds")
        }
        guard let stage, let feeds = stage.expectation.feedsPerDay else { return nil }
        let perDay = Double(feeds.lowerBound + feeds.upperBound) / 2
        return (86_400 / perDay, "typical for \(stage.title.lowercased())")
    }

    /// How long she can comfortably stay awake at this age.
    static func wakeWindow(ageDays: Int) -> TimeInterval {
        switch ageDays {
        case ..<28: return 50 * 60
        case 28..<56: return 75 * 60
        case 56..<91: return 85 * 60
        default: return 105 * 60
        }
    }

    /// Nil once the guess is spent. Plenty of babies outstay one wake window;
    /// by the end of a third, she has slept and nobody logged it.
    static func nextNap(lastWake: Date?, ageDays: Int?, now: Date = .now, stage: GuideStage? = nil) -> NapPrediction? {
        guard let lastWake, let ageDays, ageDays >= 0 else { return nil }
        if let stage { guard stage.startMonth == nil else { return nil } }
        else { guard ageDays < 183 else { return nil } }
        let window = wakeWindow(ageDays: ageDays)
        guard now < lastWake.addingTimeInterval(3 * window) else { return nil }
        return NapPrediction(expectedAt: lastWake.addingTimeInterval(window), wakeWindow: window)
    }

    /// What follows "Next feed": "in 35m", "about now", or "was expected 20m ago".
    static func phrase(for date: Date, now: Date = .now) -> String {
        let delta = date.timeIntervalSince(now)
        if abs(delta) < 5 * 60 { return "about now" }
        return delta > 0 ? "in \(Format.duration(delta))" : "was expected \(Format.duration(-delta)) ago"
    }
}
