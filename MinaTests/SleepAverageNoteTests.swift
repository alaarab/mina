import XCTest
@testable import Mina

/// Sleep is averaged over the days that have any, the rest over every full day.
/// Trends said "averaged over 7 full days" of all of them, and the report's
/// last row said nothing.
final class SleepAverageNoteTests: XCTestCase {
    private let calendar = Calendar.current

    /// A week with a bottle every morning, and sleep on the first few days.
    private func stats(sleepOn days: Int) -> [DayStat] {
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))
        func at(_ day: Int, _ hour: Int) -> Date { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: day - 8, to: today)!)! }
        let entries = (0...8).map { looseEntry(.bottle, at: at($0, 7)) } + (0..<days).map { looseEntry(.sleep, at: at($0 + 1, 9), until: at($0 + 1, 12)) }
        return TrendMath.stats(entries: entries, days: 8, now: at(8, 10), calendar: calendar)
    }

    private func footnote(_ stats: [DayStat]) -> String {
        ReportContent(babyName: "Mina", birthDate: nil, age: "", stats: stats, entries: [], growth: [], milestones: [], unit: .ounces, calendar: calendar).footnote ?? ""
    }

    func testItSaysOverWhichDays() {
        let week = stats(sleepOn: 1), average = DayAverages(week)
        XCTAssertEqual(average.days, 7)
        XCTAssertEqual(average.sleepSeconds, 3 * 3600)
        XCTAssertEqual(average.sleepNote, "Sleep is averaged over the 1 day with any logged.")
        XCTAssertTrue(footnote(week).contains("Sleep is averaged over the 1 day with any logged."), footnote(week))
    }

    func testAndNothingWhenThereIsNothingToSay() {
        for days in [0, 7] {
            XCTAssertNil(DayAverages(stats(sleepOn: days)).sleepNote, "\(days)")
            XCTAssertFalse(footnote(stats(sleepOn: days)).contains("averaged"), "\(days)")
        }
    }
}
