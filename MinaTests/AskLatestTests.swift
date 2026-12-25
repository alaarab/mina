import CoreData
import XCTest
@testable import Mina

/// "Why is she so fussy tonight" gets the Guide's lines on crying, and under them what the log knows about right now.
final class AskLatestTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 24, hour: 21, minute: 50))!

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: calendar.date(byAdding: .day, value: -40, to: now)!, in: context)
    }
    override func tearDown() { (logbook, baby) = (nil, nil) }

    private func minutesAgo(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }
    @discardableResult
    private func log(_ kind: EntryKind, _ start: Date, to end: Date? = nil, celsius: Double = 0) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: start)
        draft.endedAt = end
        if kind == .bottle { draft.amountML = 90 }
        draft.temperatureC = celsius
        return try logbook.add(draft, to: baby, in: context)
    }
    private func found(name: String? = nil) throws -> AskLatest.Found? {
        AskLatest.find(in: try context.fetch(LogEntry.request(for: baby, from: AskLatest.start(now: now))), name: name, birthDate: baby.birthDate, now: now)
    }
    private func at(_ minutes: Double) -> String { Format.time(minutesAgo(minutes)) }

    // MARK: The line

    func testTheLastFeedTheLastSleepAndTodaysTemperature() throws {
        try log(.bottle, minutesAgo(400))
        try log(.nursing, minutesAgo(190), to: minutesAgo(170))
        try log(.sleep, minutesAgo(330), to: minutesAgo(290))
        try log(.temperature, minutesAgo(405), celsius: 36.9)
        let latest = try XCTUnwrap(found())
        XCTAssertEqual(latest.line, "From the log at \(at(0)): last milk feed at \(at(190)) (3h 10m ago); slept 40m until \(at(290)) (4h 50m ago); temperature \(Measure.temperature(celsius: 36.9)) at \(at(405)).")
        XCTAssertEqual(latest.spoken, "From the log at \(at(0)): last milk feed at \(at(190)), 3 hours 10 minutes ago; slept 40 minutes until \(at(290)), 4 hours 50 minutes ago; temperature \(Measure.temperature(celsius: 36.9)) at \(at(405)).")
        XCTAssertNil(latest.advice)
        XCTAssertTrue(try XCTUnwrap(found(name: "Mina")).line.hasPrefix("From Mina's log at \(at(0)): last milk feed"), "with two children, whose it is")
    }

    func testNothingLoggedSaysNothing() throws {
        XCTAssertNil(try found())
        // Nobody wrote anything down for a day: a feed from yesterday morning isn't her last one.
        try log(.bottle, minutesAgo(25 * 60))
        try log(.sleep, minutesAgo(27 * 60), to: minutesAgo(25 * 60))
        try log(.temperature, minutesAgo(23 * 60), celsius: 37)
        try log(.diaper, minutesAgo(30))
        XCTAssertNil(try found())
    }

    func testOnlyWhatIsLoggedOfTheThree() throws {
        try log(.bottle, minutesAgo(20))
        XCTAssertEqual(try found()?.line, "From the log at \(at(0)): last milk feed at \(at(20)) (20m ago).")
    }

    func testAsleepByTheTimer() throws {
        try log(.sleep, minutesAgo(300), to: minutesAgo(240))
        try log(.sleep, minutesAgo(12))
        XCTAssertEqual(try found()?.line, "From the log at \(at(0)): sleep timer running since \(at(12)).")
    }

    /// Nobody stopped it, so nobody knows when she woke, and the nap before it isn't her last.
    func testAForgottenTimerIsNoNap() throws {
        try log(.sleep, minutesAgo(29 * 60), to: minutesAgo(28 * 60))
        try log(.sleep, minutesAgo(25 * 60))
        XCTAssertNil(try found())
    }

    /// Older babies eat as well.
    func testFoodAfterTheMilk() throws {
        try log(.solid, minutesAgo(200))
        try log(.bottle, minutesAgo(180))
        XCTAssertEqual(try found()?.line, "From the log at \(at(0)): last milk feed at \(at(180)) (3h ago).")
        try log(.solid, minutesAgo(60))
        XCTAssertEqual(try found()?.line, "From the log at \(at(0)): last milk feed at \(at(180)) (3h ago); last food at \(at(60)) (1h ago).")
    }

    /// A bottle dated tomorrow by mistake was not "just now". One from a phone a few minutes ahead was.
    func testAheadOfTheClock() throws {
        try log(.bottle, minutesAgo(-3 * 60))
        XCTAssertNil(try found())
        try log(.bottle, minutesAgo(-3))
        XCTAssertEqual(try found()?.line, "From the log at \(at(0)): last milk feed at \(at(-3)) (just now).")
    }

    // MARK: A temperature the Guide has a line for

    /// It says there what it says where the number was typed.
    func testAFeverTodayBringsTheGuidesLine() throws {
        try log(.temperature, minutesAgo(100), celsius: 38.4)
        XCTAssertEqual(try found()?.advice, Guidance.feverUnderThreeMonths)
        baby.birthDate = calendar.date(byAdding: .day, value: -120, to: now)
        XCTAssertEqual(try found()?.advice, Guidance.feverFromThreeMonths)
    }

    /// Two hours after it she is at 37, and it was still a fever today.
    func testAFeverEarlierTodayIsNotHiddenByTheLastReading() throws {
        try log(.temperature, minutesAgo(180), celsius: 38.4)
        try log(.temperature, minutesAgo(60), celsius: 37)
        let latest = try XCTUnwrap(found())
        XCTAssertEqual(latest.advice, Guidance.feverUnderThreeMonths)
        XCTAssertEqual(latest.line, "From the log at \(at(0)): temperature \(Measure.temperature(celsius: 37)) at \(at(60)), and \(Measure.temperature(celsius: 38.4)) at \(at(180)).")
    }

    // MARK: Which questions

    private func isFor(_ question: String, days: Int) -> Bool {
        let birthDate = calendar.date(byAdding: .day, value: -days, to: now)
        return AskLatest.isFor(question, answers: AskQuestions.answers(for: question, birthDate: birthDate, on: now, in: .unitedStates))
    }

    func testForHerCryingOnly() {
        for question in ["Why is she so fussy tonight?", "she won't stop crying", "how do I calm a fussy baby", "why is she cryign"] {
            for days in [40, 120, 240] { XCTAssertTrue(isFor(question, days: days), "\(question) \(days)") }
        }
        // That answer is for the parent. The rest have their own, or are for the log itself.
        for question in ["I can't take her crying any more", "she won't stop crying and I'm losing it", "did she cry a lot yesterday", "is a pacifier ok", "how much did she eat today", "do gas drops help"] {
            for days in [40, 300] { XCTAssertFalse(isFor(question, days: days), "\(question) \(days)") }
        }
        XCTAssertFalse(isFor("she cries when I leave", days: 300), "has its own from six months on")
    }

    /// No word on which of them it is.
    func testItNamesNoCause() throws {
        try log(.bottle, minutesAgo(300))
        try log(.sleep, minutesAgo(500), to: minutesAgo(480))
        try log(.temperature, minutesAgo(30), celsius: 38.9)
        let latest = try XCTUnwrap(found())
        for word in ["hungry", "tired", "because", "may be", "might", "probably", "overdue", "should"] { XCTAssertFalse(latest.line.lowercased().contains(word), word) }
    }
}
