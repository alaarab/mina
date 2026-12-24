import CoreData
import XCTest
@testable import Mina

/// The idea at the end of Today: which one, and when it stays away.
final class DailyIdeaTests: XCTestCase {
    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }
    private lazy var newYork = calendar("America/New_York")
    private lazy var birth = date(2026, 1, 10)

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0, in calendar: Calendar? = nil) -> Date {
        (calendar ?? newYork).date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    // MARK: Which one

    /// Through the clocks going forward and back, and every checklist.
    func testANewOneEveryDayFromTheListForHerAge() throws {
        var last: (month: Int, idea: String)?
        for day in 0..<1200 {
            let morning = newYork.date(byAdding: .day, value: day, to: date(2026, 1, 10, hour: 6))!
            let list = Development.checklist(birthDate: birth, on: morning, calendar: newYork)
            let idea = try XCTUnwrap(DailyIdea.pick(birthDate: birth, on: morning, calendar: newYork))
            XCTAssertTrue(list.ideas.contains(idea))
            XCTAssertEqual(DailyIdea.pick(birthDate: birth, on: newYork.date(bySettingHour: 23, minute: 59, second: 0, of: morning)!, calendar: newYork), idea, "all day")
            XCTAssertEqual(DailyIdea.pick(birthDate: birth, on: newYork.startOfDay(for: morning), calendar: newYork), idea, "from midnight")
            if let last, last.month == list.month { XCTAssertNotEqual(last.idea, idea, "day \(day)") }
            last = (list.month, idea)
        }
    }

    func testEveryIdeaGetsItsTurn() {
        let shown = Set((0..<60).compactMap { DailyIdea.pick(birthDate: birth, on: newYork.date(byAdding: .day, value: $0, to: date(2026, 1, 10, hour: 9))!, calendar: newYork) })
        XCTAssertEqual(shown, Set(Development.checklists[0].ideas))
    }

    /// One parent away: on the same date they still read the same one.
    func testBothParentsReadTheSameOne() {
        let losAngeles = calendar("America/Los_Angeles")
        for day in 1...28 {
            XCTAssertEqual(DailyIdea.pick(birthDate: birth, on: date(2026, 2, day, hour: 8), calendar: newYork),
                           DailyIdea.pick(birthDate: birth, on: date(2026, 2, day, hour: 20, in: losAngeles), calendar: losAngeles))
        }
    }

    func testNoAgeMeansNoIdea() {
        XCTAssertNil(DailyIdea.pick(birthDate: nil, on: birth, calendar: newYork))
        XCTAssertNil(DailyIdea.pick(birthDate: birth, on: date(2026, 1, 9, hour: 12), calendar: newYork), "not born yet")
        XCTAssertNotNil(DailyIdea.pick(birthDate: date(1999, 12, 1), on: date(2000, 1, 1), calendar: newYork), "a phone with its clock reset")
    }

    // MARK: When it stays away

    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    private func hasRoom(alarm: Bool = false, feedDueIn minutes: Double? = nil, goals: [Goal.Status] = [], _ entries: LogEntry...) -> Bool {
        DailyIdea.hasRoom(isAlarmWaiting: alarm, feedDue: minutes.map { now.addingTimeInterval($0 * 60) },
                          goals: goals.map { Goal(kind: .wet, title: "", value: 0, target: 1, unit: "", status: $0, detail: "") }, entries: entries, now: now)
    }

    private func reading(_ celsius: Double) -> LogEntry { looseEntry(.temperature, at: now.addingTimeInterval(-3600)) { $0.temperatureC = celsius } }

    func testItWaitsForEverythingElse() {
        XCTAssertTrue(hasRoom())
        XCTAssertTrue(hasRoom(feedDueIn: 60, goals: [.onTrack, .behind, .done], looseEntry(.bottle, at: now), reading(37.2)))
        XCTAssertFalse(hasRoom(alarm: true))
        XCTAssertFalse(hasRoom(goals: [.done, .short]))
        XCTAssertTrue(hasRoom(feedDueIn: -10), "due about now")
        XCTAssertFalse(hasRoom(feedDueIn: -20))
    }

    /// Also after a lower one: it may only be the medicine.
    func testNotWithAFever() {
        XCTAssertFalse(hasRoom(reading(38)))
        XCTAssertFalse(hasRoom(reading(Measure.celsius(fromDisplay: 100.4, unit: .imperial))))
        XCTAssertFalse(hasRoom(reading(37), reading(39.1)))
        XCTAssertTrue(hasRoom(reading(37.9)))
    }

    /// Every warning in the goals card comes with a goal that is short.
    func testAConcernAlwaysHasAShortGoal() {
        for status in [Goal.Status.onTrack, .behind, .done] {
            let goals = [Goal.Kind.wet, .feedGap].map { Goal(kind: $0, title: "", value: 0, target: 4, unit: "", status: status, detail: "") }
            XCTAssertNil(Goals.concern(goals, ageDays: 7))
        }
    }
}
