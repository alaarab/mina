import CoreData
import XCTest
@testable import Mina

/// Trends' tummy time chart: what a day's bar adds up, and a band that says
/// what Learning & play says.
final class TummyTimeTrendTests: XCTestCase {
    private var persistence: PersistenceController!
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private var calendar: Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return result
    }

    override func setUpWithError() throws {
        persistence = PersistenceController(inMemory: true)
        logbook = Logbook(persistence: persistence)
        context = persistence.container.viewContext
        baby = try logbook.createBaby(name: "Test", birthDate: at(1), in: context)
    }

    private func at(_ day: Int, _ hour: Int = 12, _ minute: Int = 0) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute)))
    }

    private func log(_ kind: EntryKind, _ start: Date, minutes: Double?) throws {
        var draft = EntryDraft(kind: kind, startedAt: start)
        draft.endedAt = minutes.map { start.addingTimeInterval($0 * 60) }
        try logbook.add(draft, to: baby, in: context, save: false)
    }

    func testADaysBarIsAllOfItAndAnEmptyDayHasNone() throws {
        try log(.tummyTime, at(17, 9), minutes: 4)
        try log(.tummyTime, at(17, 16), minutes: 7.5)
        try log(.sleep, at(18, 9), minutes: 60)
        try log(.tummyTime, at(19, 23, 58), minutes: 6)
        try log(.tummyTime, at(20, 9), minutes: nil)
        let stats = TrendMath.stats(entries: logbook.entries(for: baby, from: .distantPast, in: context), days: 4, now: try at(20), calendar: calendar)
        XCTAssertEqual(stats.map(\.tummySeconds), [11.5 * 60, 0, 6.0 * 60, 0], "past midnight it stays with the day it began; one with no length adds nothing")
    }

    func testTummyTimeAloneIsNotADayOfLogging() throws {
        try log(.nursing, at(16, 9), minutes: 10)
        try log(.tummyTime, at(18, 9), minutes: 10)
        let stats = TrendMath.stats(entries: logbook.entries(for: baby, from: .distantPast, in: context), days: 4, now: try at(20), calendar: calendar)
        XCTAssertEqual(stats.map(\.isFull), [false, false, false, false], "it must not pull the feed average down")
    }

    /// The band, its caption, the note and the 2-month idea change together.
    func testTheBandIsWhatTheNoteSays() throws {
        let range = Development.tummyTimeMinutes
        let aim = "\(range.lowerBound)–\(range.upperBound) minutes a day"
        let note = try XCTUnwrap(Development.notes.first { $0.id == "tummy" })
        XCTAssertTrue(note.found.contains("\(aim) by 7 weeks"), note.found)
        XCTAssertTrue(Development.checklists[0].ideas.contains { $0.contains("\(aim) by 7 weeks") })
        XCTAssertTrue(Development.aboutTummyTimeMinutes.contains(aim))
        for words in ["by 7 weeks", "World Health Organization suggests at least 30 minutes", "until she can move around"] {
            XCTAssertTrue(note.found.contains(words), words)
            XCTAssertTrue(Development.aboutTummyTimeMinutes.contains(words), words)
        }
    }
}
