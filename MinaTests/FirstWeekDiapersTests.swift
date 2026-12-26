import CoreData
import XCTest
@testable import Mina

/// What the Guide has under "Worth a call" about a first week's diapers, on Today too, and only for a log that has them.
final class FirstWeekDiapersTests: XCTestCase {
    private let calendar = Calendar.current
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 15) -> Date { calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))! }
    private func diaper(_ kind: DiaperKind, _ at: Date) -> LogEntry { looseEntry(.diaper, at: at) { $0.diaper = kind } }
    private func feeds(from: Date, to: Date, every hours: Double = 3) -> [LogEntry] {
        stride(from: from.timeIntervalSince1970, to: to.timeIntervalSince1970, by: hours * 3600).map { looseEntry(.bottle, at: Date(timeIntervalSince1970: $0)) { $0.amountML = 45 } }
    }

    private func message(_ entries: [LogEntry], day: Int, now: Date) -> String? {
        let age = day - 1, summary = DaySummary(entries: entries, day: now, now: now), lastFeed = entries.filter { $0.kind.isFeed }.compactMap(\.startedAt).max()
        let goals = Goals.evaluate(summary: summary, lastFeed: lastFeed, stage: Guidance.stage(forAgeDays: age), ageDays: age, now: now)
        return NewbornLog(entries, now: now).message(goals, summary: summary, ageDays: age)
    }

    // MARK: Wet ones on days 4 and 5

    private let yesterday = [DiaperKind.wet, .both, .wet]
    private func evening(wet: Int, day: Int, yesterday: [DiaperKind]? = nil, now: Date? = nil) -> String? {
        let now = now ?? at(21, 30)
        let before = (yesterday ?? self.yesterday).enumerated().map { diaper($1, at(5 + $0 * 6, day: 14)) }
        return message(feeds(from: at(6, day: 14), to: now) + before + (0..<wet).map { diaper(.wet, at(2 + $0 * 3)) } + [diaper(.dirty, at(15))], day: day, now: now)
    }

    func testFewerThanThreeWetOnDaysFourAndFive() {
        for day in [4, 5] {
            XCTAssertEqual(evening(wet: 2, day: day), "2 wet diapers logged today, day \(day). Fewer than 3 is worth a call to the pediatrician.")
            XCTAssertEqual(evening(wet: 1, day: day), "1 wet diaper logged today, day \(day). Fewer than 3 is worth a call to the pediatrician.")
            XCTAssertEqual(evening(wet: 0, day: day), "No wet diapers logged today, day \(day). Fewer than 3 is worth a call to the pediatrician.")
            XCTAssertNil(evening(wet: 3, day: day), "\"3 wet diapers per day can be normal while milk is coming in\"")
            XCTAssertNil(evening(wet: 1, day: day, now: at(20, 30)), "the day isn't over")
            XCTAssertNil(evening(wet: 1, day: day, yesterday: []), "nobody writes them down")
            XCTAssertNil(evening(wet: 1, day: day, yesterday: [.wet]), "or hardly")
        }
        XCTAssertEqual(evening(wet: 2, day: 6), "Fewer than 6 wet diapers after day 5 is worth a call to the pediatrician.", "and only that")
        XCTAssertEqual(evening(wet: 2, day: 3), "2 wet diapers logged today, day 3. Fewer than her age in days is worth a call to the pediatrician.")
    }

    func testTheGuideSaysTheSame() {
        XCTAssertTrue(Guidance.stage(forAgeDays: 3).watchFor.contains("Fewer than 3 wet diapers on day 4 or 5."))
        XCTAssertTrue(Guidance.stage(forAgeDays: 4).watchFor.contains("No stool in 24 hours during the first week."))
        for page in ["symptom=Breast-Feeding+Questions", "How-Often-and-How-Much-Should-Your-Baby-Eat.aspx"] { XCTAssertTrue(Guidance.sources.contains { $0.url.hasSuffix(page) }, page) }
    }

    // MARK: No dirty one in 24 hours

    private let noStool = "No dirty diaper logged in over 24 hours. If she really hasn't had one, that is worth a call to the pediatrician in her first week."
    /// Wet ones all along, every `hours`, and a dirty one at `dirty`.
    private func wetAllAlong(dirty: Date?, every hours: Double = 4, day: Int = 4, now: Date, leavingOut: (Date) -> Bool = { _ in false }) -> String? {
        let wet = stride(from: at(1, day: 14).timeIntervalSince1970, to: now.timeIntervalSince1970, by: hours * 3600).map { Date(timeIntervalSince1970: $0) }.filter { !leavingOut($0) }.map { diaper(.wet, $0) }
        return message(feeds(from: at(1, day: 14), to: now) + wet + (dirty.map { [diaper(.both, $0)] } ?? []), day: day, now: now)
    }

    func testCoverageSurvivesMidnightOnToday() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Test", birthDate: at(0, day: 11), in: context)
        for date in [at(22, day: 14), at(2), at(6), at(10), at(14), at(18), at(22)] {
            var draft = EntryDraft(kind: .diaper, startedAt: date)
            draft.diaper = .wet
            try logbook.add(draft, to: baby, in: context, save: false)
        }
        try context.save()
        for now in [at(23, 59), at(0, 1, day: 16)] {
            let entries = try context.fetch(TodayLog.request(for: baby, now: now))
            let facts = TodayFacts(baby: baby, now: now, logbook: logbook, in: context)
            let newborn = NewbornLog(entries, now: now), summary = DaySummary(entries: entries, day: now, now: now)
            let goals = facts.goals(for: summary, lastFeed: nil, newborn: newborn, custom: [:])
            XCTAssertEqual(facts.concern(goals, summary: summary, newborn: newborn), noStool)
        }
    }

    func testTheHourBeforeAShortYesterdayStillCounts() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, minute: 1)))
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Test", birthDate: now.addingTimeInterval(-4 * 86_400), in: context)
        var draft = EntryDraft(kind: .diaper, startedAt: now.addingTimeInterval(-23.5 * 3600))
        draft.diaper = .both
        let diaper = try logbook.add(draft, to: baby, in: context, save: false)
        XCTAssertEqual(try context.fetch(TodayLog.request(for: baby, now: now, calendar: calendar)), [diaper])
    }

    func testNoStoolInTwentyFourHours() {
        for day in 2...7 {
            XCTAssertEqual(wetAllAlong(dirty: at(9, 30, day: 14), day: day, now: at(10)), noStool, "day \(day)")
            XCTAssertNil(wetAllAlong(dirty: at(10, 30, day: 14), day: day, now: at(10)), "23 and a half hours, day \(day)")
        }
        XCTAssertEqual(wetAllAlong(dirty: nil, now: at(10)), noStool, "none at all since they began")
        XCTAssertNil(wetAllAlong(dirty: nil, day: 1, now: at(10)), "the day she is born")
        XCTAssertNil(wetAllAlong(dirty: nil, day: 8, now: at(10)), "after the first week a breastfed baby can go longer, and the Guide has no number")
    }

    /// Whoever had the night slept or forgot: what was in those diapers nobody knows.
    func testNotWhereANightIsMissing() {
        XCTAssertNil(wetAllAlong(dirty: nil, now: at(10)) { $0 > self.at(21, 30, day: 14) && $0 < self.at(7) })
        XCTAssertNil(wetAllAlong(dirty: nil, every: 9, now: at(10)), "or where they are written down now and then")
        XCTAssertNil(message(feeds(from: at(1, day: 14), to: at(10)), day: 4, now: at(10)), "or never")
        XCTAssertNil(message([diaper(.wet, at(3)), diaper(.wet, at(9))], day: 4, now: at(10)), "or since a few hours ago")
    }

    /// One message, not three: waking her comes first, a line each after it.
    func testAllOfItIsOneMessage() {
        let now = at(21, 30)
        let entries = [looseEntry(.bottle, at: at(16)), looseEntry(.bottle, at: at(1)), looseEntry(.bottle, at: at(6)), looseEntry(.bottle, at: at(11)), diaper(.wet, at(5, day: 14)), diaper(.dirty, at(16, day: 14)),
                       diaper(.wet, at(21, day: 14)), diaper(.wet, at(5)), diaper(.wet, at(13))]
        XCTAssertEqual(message(entries, day: 5, now: now), """
        Newborns should be woken to feed every 4 hours until they're back to birth weight.
        2 wet diapers logged today, day 5. Fewer than 3 is worth a call to the pediatrician.
        """)
        XCTAssertTrue(message(entries + [diaper(.wet, at(19))], day: 5, now: now)?.hasSuffix("back to birth weight.\n" + noStool) ?? false)
    }

    // MARK: Ordinary weeks

    /// Sixty made-up first weeks, asked every hour. Diapers are written down whenever she is changed, or by day only, or by one parent of two
    /// at night, and one in twenty is forgotten anyway. Wrong is to say it to a family whose baby had a stool in those 24 hours.
    func testItIsHardlyEverWrong() {
        for (family, most) in [("all", 3), ("by day", 0), ("one of two", 3)] {
            var wrong = 0
            for number in 0..<60 {
                var dice = Dice(number: number), entries: [LogEntry] = [], stools: [Date] = [], changed = at(5, day: 1)
                while changed < at(0, day: 8) {
                    let day = calendar.component(.day, from: changed), hour = calendar.component(.hour, from: changed), isNight = hour >= 22 || hour < 7
                    entries.append(looseEntry(.nursing, at: changed.addingTimeInterval(-600), until: changed))
                    // A stool every third change at first, then every other, and wet nearly always from the fifth day.
                    let isDirty = dice.roll() < (day < 4 ? 0.35 : 0.5), isWet = dice.roll() < [0.3, 0.4, 0.5, 0.65, 0.85, 0.9, 0.9][day - 1]
                    let isForgotten = dice.roll() < 0.05 || isNight && (family == "by day" || family == "one of two" && (hour < 7 ? day - 1 : day) % 2 == 0)
                    if isDirty { stools.append(changed) }
                    if isDirty || isWet, !isForgotten { entries.append(diaper(isDirty && isWet ? .both : isDirty ? .dirty : .wet, changed)) }
                    changed += (2 + dice.roll() * 1.5) * 3600
                }
                let isWrong = (24..<168).contains { hour in
                    let now = at(0, 30, day: 1).addingTimeInterval(Double(hour) * 3600), start = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now))!
                    guard stools.contains(where: { $0 <= now && now.timeIntervalSince($0) <= 86_400 }) else { return false }
                    return message(entries.filter { $0.startedAt! >= start && $0.startedAt! <= now }, day: hour / 24 + 1, now: now)?.contains("No dirty diaper") ?? false
                }
                wrong += isWrong ? 1 : 0
            }
            XCTAssertLessThanOrEqual(wrong, most, "of 60 families who write them down: \(family)")
        }
    }

    /// The same numbers every time.
    private struct Dice {
        var state: UInt64
        init(number: Int) { state = UInt64(number) &* 0x9E37_79B9_7F4A_7C15 &+ 1 }
        mutating func roll() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 33) / Double(1 << 31)
        }
    }
}
