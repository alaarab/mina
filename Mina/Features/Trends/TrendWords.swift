import Foundation

/// What Trends says around its charts, and which of them it draws: only what is logged,
/// and how much that is only once.
enum TrendWords {
    enum Chart: Equatable { case food, bottle, feeds, sleep, diapers }

    /// In the order on the screen. A baby who only nurses has her feeds counted: in
    /// ounces she had fourteen bars of no height.
    static func charts(_ stats: [DayStat]) -> [Chart] {
        func any(_ isLogged: (DaySummary) -> Bool) -> Bool { stats.contains { isLogged($0.summary) } }
        var charts: [Chart] = []
        if any({ $0.foods > 0 }) { charts.append(.food) }
        if any({ $0.bottleML > 0 }) { charts.append(.bottle) } else if any({ $0.feeds > 0 }) { charts.append(.feeds) }
        if any({ $0.sleepSeconds > 0 }) { charts.append(.sleep) }
        if any({ $0.diapers > 0 }) { charts.append(.diapers) }
        return charts
    }

    static func nothingYet(_ stats: [DayStat]) -> String? {
        charts(stats).isEmpty ? "Trends fill in as you log. Come back after a few days." : nil
    }

    /// Under the averages. Today's bar is paler by day and darker at night, and always the
    /// last. Nil before the first full day, which the tiles say.
    static func averages(_ average: DayAverages) -> String? {
        guard average.days > 0 else { return nil }
        return [average.days < 7 ? "Averaged over \(Format.count(average.days, "full day")) of logging." : nil,
                average.sleepNote, average.diaperNote, "Today, the last bar, counts once it's over."].compactMap { $0 }.joined(separator: " ")
    }
}
