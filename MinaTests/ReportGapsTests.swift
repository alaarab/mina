import XCTest
@testable import Mina

/// The page a doctor reads, for a girl of nine months whose two parents don't
/// both write down everything.
final class ReportGapsTests: XCTestCase {
    private let calendar = Calendar.current
    private let today = Calendar.current.startOfDay(for: Date(timeIntervalSince1970: 1_780_000_000))
    private var now: Date { at(0, 10) }

    /// `day` 0 is today, -1 yesterday.
    private func at(_ day: Int, _ hour: Int) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: day, to: today)!)!
    }

    /// Six bottles a day for two weeks and a day, and nothing else.
    private var bottles: [LogEntry] {
        (-15...0).flatMap { day in [0, 7, 11, 15, 18, 21].map { looseEntry(.bottle, at: at(day, $0)) { $0.amountML = 180 } } }.filter { $0.startedAt! <= now }
    }
    private func diaper(_ day: Int, _ hour: Int, _ kind: DiaperKind) -> LogEntry { looseEntry(.diaper, at: at(day, hour)) { $0.diaper = kind } }

    private func stats(_ entries: [LogEntry]) -> [DayStat] { Array(TrendMath.stats(entries: entries, days: 14, now: now, calendar: calendar).suffix(8)) }
    private func report(_ entries: [LogEntry]) -> ReportContent {
        let sorted = entries.sorted { $0.startedAt! > $1.startedAt! }
        return ReportContent(babyName: "Mina", birthDate: nil, age: "", stats: stats(entries), entries: sorted, growth: [], milestones: [], unit: .milliliters, calendar: calendar)
    }
    private func column(_ name: String, of report: ReportContent) -> [String] {
        let index = ReportContent.columns.firstIndex(of: name)!
        return report.rows.map { $0[index] } + [report.average?[index] ?? ""]
    }

    // MARK: Nobody writes it down

    /// "0 wet" every day for a week, and "0.0" under it, is a very sick baby.
    func testDiapersNobodyLogsAreNotNoDiapers() {
        let report = report(bottles)
        XCTAssertEqual(column("Feeds", of: report), Array(repeating: "6", count: 7) + ["2", "6.0"])
        for name in ["Wet", "Dirty", "Food"] { XCTAssertEqual(column(name, of: report), Array(repeating: "–", count: 9), name) }
        XCTAssertTrue(report.footnote?.contains("– None logged, which may not mean there was none.") ?? false, report.footnote ?? "")
    }

    func testNorAreFeedsForAFamilyThatTimesOnlySleep() {
        let report = report((-15 ... -1).map { looseEntry(.sleep, at: at($0, 9), until: at($0, 11)) })
        XCTAssertEqual(column("Feeds", of: report), Array(repeating: "–", count: 9))
        XCTAssertEqual(column("Sleep", of: report).last, "2h")
    }

    /// Somebody keeping an eye on her poops writes down only those. A day
    /// without is one without, and says nothing of the wet ones.
    func testOnlyTheDirtyOnes() {
        let report = report(bottles + [-7, -5, -3, -1].map { diaper($0, 9, .dirty) })
        XCTAssertEqual(column("Dirty", of: report), ["1", "–", "1", "–", "1", "–", "1", "–", "0.6"])
        XCTAssertEqual(column("Wet", of: report), Array(repeating: "–", count: 9))
    }

    // MARK: One parent does

    /// Five wet ones on each of her days and none on the other's was 2.1 a day.
    func testDiapersAreAveragedOverTheDaysThatHaveAny() {
        let entries = bottles + [-6, -4, -2].flatMap { day in [6, 9, 12, 16].map { diaper(day, $0, .wet) } + [diaper(day, 19, .both)] }
        let report = report(entries), average = DayAverages(stats(entries))
        XCTAssertEqual(column("Wet", of: report), ["–", "5", "–", "5", "–", "5", "–", "–", "5.0"])
        XCTAssertEqual(column("Dirty", of: report).last, "1.0")
        XCTAssertEqual(average.diapers, 5)
        XCTAssertEqual(average.days, 7)
        XCTAssertTrue(report.footnote?.contains("Diapers are averaged over the 3 days with any logged.") ?? false, report.footnote ?? "")
    }

    /// Once a diaper is there, what it wasn't is known.
    func testADayWithOnlyDirtyOnesHadNoWetOne() {
        let report = report(bottles + (-7 ... -2).map { diaper($0, 9, .wet) } + [diaper(-1, 9, .dirty)])
        XCTAssertEqual(column("Wet", of: report), ["1", "1", "1", "1", "1", "1", "0", "–", "0.9"])
    }
}
