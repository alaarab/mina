import XCTest
@testable import Mina

/// "No urine in more than 8 hours" is in the Guide, and Today had only how many there were. It says how long ago the last
/// one was logged, and leaves whether to call to who changed her: the log can't tell a dry night from one nobody wrote down.
final class LastWetDiaperTests: XCTestCase {
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 15) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))! }

    private func diaper(_ kind: DiaperKind?, _ at: Date) -> LogEntry { looseEntry(.diaper, at: at) { $0.diaper = kind } }

    private func goals(_ entries: [LogEntry], ageDays: Int, now: Date) -> [Goal] {
        // Fed all along, and from before today, so that all of today can be judged.
        let entries = entries + [looseEntry(.bottle, at: at(8, day: 14)), looseEntry(.bottle, at: now.addingTimeInterval(-3600))]
        return Goals.evaluate(summary: DaySummary(entries: entries, day: now, now: now), lastFeed: now.addingTimeInterval(-3600), stage: Guidance.stage(forAgeDays: ageDays), ageDays: ageDays,
                              lastWet: NewbornLog(entries, now: now).lastWet, now: now)
    }
    private func row(_ entries: [LogEntry], ageDays: Int = 9, now: Date? = nil) -> String? { goals(entries, ageDays: ageDays, now: now ?? at(7)).first { $0.kind == .wet }?.detail }

    func testItSaysHowLongAgoFromEightHoursOn() {
        let night = [diaper(.wet, at(20, day: 14)), diaper(.both, at(21, 40, day: 14)), diaper(.dirty, at(3))]
        XCTAssertEqual(row(night), "0 of 6 · a bit behind · last one logged 9h 20m ago", "a dirty one is not a wet one")
        XCTAssertEqual(row(night, now: at(5, 40)), "0 of 6 · a bit behind")
        XCTAssertEqual(row(night, now: at(5, 41)), "0 of 6 · a bit behind · last one logged 8h 1m ago")
        XCTAssertEqual(row(night + [diaper(.wet, at(5))]), "1 of 6 · on track")
        XCTAssertEqual(row([diaper(nil, at(6))]), "1 of 6 · on track", "from before there was a kind, counted as wet everywhere")
    }

    /// Before day 5 there are one or two in a day, and from a month on she sleeps that long.
    func testOnlyInTheWeeksTheGuideMeans() {
        let night = [diaper(.wet, at(21, day: 14))]
        for day in [5, 6, 13, 14, 27] { XCTAssertTrue(row(night, ageDays: day)?.hasSuffix("last one logged 10h ago") ?? false, "\(day) days") }
        for day in [1, 4, 28, 60, 182] { XCTAssertFalse(row(night, ageDays: day)?.contains("ago") ?? true, "\(day) days") }
    }

    /// No call, no color and no room taken from the idea of the day: a family that sleeps while nobody writes reads this every morning.
    func testItIsNoWarning() {
        let now = at(7), goals = goals([diaper(.wet, at(20, day: 14))], ageDays: 9, now: now)
        XCTAssertNil(Goals.concern(goals, ageDays: 9))
        XCTAssertEqual(goals.first { $0.kind == .wet }?.status, .behind, "as without it")
        XCTAssertTrue(DailyIdea.hasRoom(isAlarmWaiting: false, feedDue: nil, goals: goals, entries: [], now: now))
    }

    func testNothingLoggedSaysNothingNew() {
        XCTAssertEqual(row([]), "0 of 6 · a bit behind")
        XCTAssertNil(NewbornLog([diaper(.wet, at(9))], now: at(7)).lastWet, "one still ahead is a slip in the editor")
    }
}
