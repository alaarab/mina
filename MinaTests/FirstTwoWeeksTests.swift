import XCTest
@testable import Mina

/// What Today says to parents of a newborn who eats and wets too little, held against the Guide.
final class FirstTwoWeeksTests: XCTestCase {
    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 15) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour, minute: minute))! }

    /// `day` as the Guide counts them: the day she is born is day 1.
    private func concern(day: Int, wet: Int, hoursSinceFeed: Double = 1, now: Date? = nil) -> String? {
        let now = now ?? at(21, 30), age = day - 1
        var entries = (0..<wet).map { looseEntry(.diaper, at: at(1 + $0 * 2)) { $0.diaper = .wet } }
        // From before today, so that all of today can be judged.
        entries.append(looseEntry(.bottle, at: at(20, day: 14)) { $0.amountML = 30 })
        let summary = DaySummary(entries: entries, day: now, now: now)
        let goals = Goals.evaluate(summary: summary, lastFeed: now.addingTimeInterval(-hoursSinceFeed * 3600), stage: Guidance.stage(forAgeDays: age), ageDays: age, now: now)
        return Goals.concern(goals, ageDays: age)
    }
    private let wake = "Newborns should be woken to feed every 4 hours until they're back to birth weight."

    /// "Worth a call: Fewer wet diapers than her age in days (day 2 with only 1 wet)." Today had only "1 of 3 · short today".
    func testFewWetDiapersInTheFirstDaysAreWorthACallOnTodayToo() {
        XCTAssertEqual(concern(day: 2, wet: 1), "1 wet diaper logged today, day 2. Fewer than her age in days is worth a call to the pediatrician.")
        XCTAssertEqual(concern(day: 3, wet: 0), "No wet diapers logged today, day 3. Fewer than her age in days is worth a call to the pediatrician.")
        XCTAssertEqual(concern(day: 3, wet: 2), "2 wet diapers logged today, day 3. Fewer than her age in days is worth a call to the pediatrician.")
        for day in 2...3 { XCTAssertNil(concern(day: day, wet: day), "day \(day)") }
        for day in 4...5 { XCTAssertNil(concern(day: day, wet: 1), "the Guide has a number for day \(day), and no call") }
        XCTAssertNil(concern(day: 1, wet: 0), "she may have been born an hour ago")
        XCTAssertNil(concern(day: 3, wet: 1, now: at(14)), "the day isn't over")
    }

    /// The last feed six hours ago hid that she has had two wet diapers all day.
    func testWakingHerDoesNotHideTheCall() {
        for day in 2...3 { XCTAssertEqual(concern(day: day, wet: 1, hoursSinceFeed: 6), "\(wake) 1 wet diaper logged today, day \(day). Fewer than her age in days is worth a call to the pediatrician.") }
        for day in [8, 13] { XCTAssertEqual(concern(day: day, wet: 2, hoursSinceFeed: 6), "\(wake) Fewer than 6 wet diapers after day 5 is worth a call to the pediatrician.") }
        XCTAssertEqual(concern(day: 8, wet: 6, hoursSinceFeed: 6), wake)
        XCTAssertNil(concern(day: 8, wet: 6))
    }
}
