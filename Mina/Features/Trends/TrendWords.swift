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

    enum Tile: CaseIterable { case food, feeds, diapers, sleep }

    /// Over the last week and today. From her first birthday only what is logged, as on
    /// Today: "Feeds –, none logged" was there for as long as she no longer had any.
    static func tiles(_ recent: some Collection<DayStat>, isToddler: Bool) -> [Tile] {
        func isLogged(_ tile: Tile) -> Bool {
            recent.map(\.summary).contains { day in
                switch tile {
                case .food: return day.foods > 0
                case .feeds: return day.feeds > 0
                case .diapers: return day.diapers > 0
                case .sleep: return day.sleepSeconds > 0
                }
            }
        }
        guard isToddler else { return Tile.allCases.filter { $0 != .food || isLogged($0) } }
        let logged = Tile.allCases.filter(isLogged)
        return logged.isEmpty ? [.food, .diapers, .sleep] : logged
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
