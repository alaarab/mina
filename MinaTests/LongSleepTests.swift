import Foundation
import XCTest
@testable import Mina

/// The phone was put down at 9 PM with the timer on and picked up again the next
/// afternoon. "Slept 17h" went into every total and nothing said that it can't be.
final class LongSleepTests: XCTestCase {
    private let calendar = Calendar.current
    /// 4 PM.
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 24, hour: 16))!

    private func ago(days: Int, hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: calendar.date(byAdding: .day, value: -days, to: now)!)!
    }
    private func born(daysAgo days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now))! }
    private func find(_ entries: [LogEntry], age days: Int? = 20, answered: String = "", at time: Date? = nil) -> [LongSleep] {
        LongSleep.find(in: entries, birthDate: days.map(born), from: ago(days: 1, hour: 0), answered: answered, now: time ?? now)
    }
    private func sleep(hours: Double, startedAt start: Date) -> LogEntry { looseEntry(.sleep, at: start, until: start.addingTimeInterval(hours * 3600)) { $0.id = UUID() } }

    override func setUp() { Prefs.defaults.removeObject(forKey: LongSleep.answeredKey) }
    override func tearDown() { Prefs.defaults.removeObject(forKey: LongSleep.answeredKey) }

    // MARK: Where the line is

    /// A night of 12 hours is real at ten months, and no newborn's.
    func testTheLineGoesByHerAge() {
        let night = sleep(hours: 12, startedAt: ago(days: 1, hour: 19))
        XCTAssertEqual(find([night], age: 20).map(\.hours), [12.0])
        XCTAssertEqual(find([night], age: 91).count, 1, "13 weeks today, a day less when it began")
        XCTAssertTrue(find([night], age: 92).isEmpty)
        XCTAssertTrue(find([night], age: 300).isEmpty)
        XCTAssertTrue(find([night], age: nil).isEmpty, "nobody said how old she is")
        XCTAssertTrue(find([sleep(hours: 10, startedAt: ago(days: 1, hour: 19))]).isEmpty)
        for age in [92, 300, 900, 1500, nil] {
            XCTAssertEqual(find([sleep(hours: 17, startedAt: ago(days: 1, hour: 21))], age: age).count, 1)
            XCTAssertTrue(find([sleep(hours: 14, startedAt: ago(days: 1, hour: 21))], age: age).isEmpty)
        }
    }

    // MARK: Which ones

    func testOneStillRunning() throws {
        let running = looseEntry(.sleep, at: ago(days: 0, hour: 5)) { $0.id = UUID() }
        let found = try XCTUnwrap(find([running]).first)
        XCTAssertTrue(found.isRunning)
        XCTAssertEqual(found.hours, 11)
        XCTAssertTrue(found.detail(canEdit: true, now: now).contains("still running"), found.detail(canEdit: true, now: now))
        XCTAssertTrue(find([running], at: ago(days: 0, hour: 14)).isEmpty, "nine hours so far")
    }

    /// Left open on the other phone, it counts up to the next sleep, and is as long as its row says.
    func testOneTheNextSleepEnded() {
        let left = looseEntry(.sleep, at: ago(days: 1, hour: 22)), next = looseEntry(.sleep, at: ago(days: 0, hour: 10), until: ago(days: 0, hour: 11))
        XCTAssertEqual(find([next, left]).map(\.hours), [12.0])
        XCTAssertEqual(find([next, left]).map(\.isRunning), [false])
    }

    /// Forgotten for days, it counts for nothing, so nothing is too much.
    func testOneThatCountsForNothingIsLeftAlone() {
        XCTAssertTrue(find([looseEntry(.sleep, at: ago(days: 1, hour: 1))]).isEmpty)
    }

    func testOnlySleepInTheDaysShown() {
        let over = sleep(hours: 11, startedAt: ago(days: 2, hour: 8)), intoYesterday = sleep(hours: 11, startedAt: ago(days: 2, hour: 20))
        XCTAssertEqual(find([over, intoYesterday]).map(\.entry), [intoYesterday])
        XCTAssertTrue(find([looseEntry(.tummyTime, at: ago(days: 1, hour: 1), until: ago(days: 1, hour: 20))]).isEmpty)
    }

    func testTheLongestFirst() {
        XCTAssertEqual(find([sleep(hours: 11, startedAt: ago(days: 0, hour: 1)), sleep(hours: 17, startedAt: ago(days: 1, hour: 6))]).map(\.hours), [17.0, 11.0])
    }

    // MARK: "She did"

    func testAnAnswerHoldsForThatLength() throws {
        let night = sleep(hours: 11, startedAt: ago(days: 1, hour: 20))
        let answered = DuplicateQuestion.remembering(try XCTUnwrap(find([night]).first?.id), in: "")
        XCTAssertTrue(find([night], answered: answered).isEmpty)
        night.endedAt = night.endedAt?.addingTimeInterval(6 * 3600)
        XCTAssertEqual(find([night], answered: answered).count, 1)
    }

    // MARK: Where the totals are

    func testWords() throws {
        let found = try XCTUnwrap(find([sleep(hours: 17, startedAt: ago(days: 1, hour: 21).addingTimeInterval(-7 * 3600))]).first)
        XCTAssertEqual(found.title, "17h is very long for one sleep")
        let edit = found.detail(canEdit: true, now: now), look = found.detail(canEdit: false, now: now)
        XCTAssertEqual(edit, "Yesterday, \(Format.time(ago(days: 1, hour: 14))) to \(Format.time(ago(days: 0, hour: 7))). If she woke sooner, the total counts too much. Tap to set when she woke.")
        XCTAssertFalse(look.contains("Tap"), "a grandparent who can only look")
    }

    func testTheReportSaysSo() {
        let sleeps = [sleep(hours: 17, startedAt: ago(days: 2, hour: 21)), sleep(hours: 2, startedAt: ago(days: 3, hour: 9))]
        func footnote(_ answered: String = "") -> String {
            ReportContent(babyName: "Mina", birthDate: born(daysAgo: 20), age: "", stats: TrendMath.stats(entries: sleeps, days: 8, now: now), entries: sleeps, growth: [], milestones: [],
                          unit: .ounces, longSleepsAnswered: answered, now: now).footnote ?? ""
        }
        let day = ago(days: 2, hour: 21).formatted(.dateTime.weekday(.abbreviated).day())
        XCTAssertTrue(footnote().contains("Very long for one sleep, so its timer may have run on: 17h on \(day)."), footnote())
        XCTAssertFalse(footnote(find(sleeps)[0].id!).contains("Very long"))
    }

    func testAskSaysSo() throws {
        func longest(_ sleep: LogEntry) throws -> String {
            let text = AskContext.build(babyName: "Mina", birthDate: born(daysAgo: 20), entries: [sleep], unit: .ounces, now: now)
            return try XCTUnwrap(text.components(separatedBy: "\n").first { $0.hasPrefix("Longest single sleep") })
        }
        let night = sleep(hours: 17, startedAt: ago(days: 2, hour: 21))
        XCTAssertTrue(try longest(night).hasSuffix("Very long for one sleep: its timer may have run on."))
        Prefs.defaults.set(LongSleep.find(in: [night], birthDate: born(daysAgo: 20), from: .distantPast, now: now).first?.id, forKey: LongSleep.answeredKey)
        XCTAssertFalse(try longest(night).contains("Very long"), "her parents said it's right")
        XCTAssertFalse(try longest(sleep(hours: 5, startedAt: ago(days: 2, hour: 21))).contains("Very long"))
    }
}

private extension LongSleep {
    var hours: Double { length / 3600 }
}
