import CoreData
import XCTest
@testable import Mina

/// One Sunday notification, whichever twin was logged last.
final class DigestForEveryBabyTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current
    private let ounce = VolumeUnit.millilitersPerOunce
    /// Sunday, 14 June 2026, 7 PM: the week is the 7th to the 13th.
    private lazy var fire = calendar.date(from: DateComponents(year: 2026, month: 6, day: 14, hour: 19))!

    override func setUp() { logbook = Logbook(persistence: PersistenceController(inMemory: true)) }
    override func tearDown() { logbook = nil }

    private func baby(_ name: String) throws -> Baby { try logbook.createBaby(name: name, birthDate: fire.addingTimeInterval(-60 * 86_400), in: context) }

    /// `feeds` bottles, a wet diaper with each, a dirty one and a 4 h sleep, on each of these days before Sunday.
    private func log(_ baby: Baby, days: ClosedRange<Int>, feeds: Int, ounces: Double) throws {
        for day in days {
            let start = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -day, to: fire)!)
            for feed in 0..<feeds {
                var bottle = EntryDraft(kind: .bottle, startedAt: start.addingTimeInterval(Double(feed) * 2 * 3600 + 600))
                bottle.amountML = ounces * ounce
                try logbook.add(bottle, to: baby, in: context, save: false)
                var diaper = EntryDraft(kind: .diaper, startedAt: bottle.startedAt)
                diaper.diaper = feed == 0 ? .both : .wet
                try logbook.add(diaper, to: baby, in: context, save: false)
            }
            var sleep = EntryDraft(kind: .sleep, startedAt: start.addingTimeInterval(1800))
            sleep.endedAt = sleep.startedAt.addingTimeInterval(4 * 3600)
            try logbook.add(sleep, to: baby, in: context, save: false)
        }
        try context.save()
    }

    private func digest(_ unit: VolumeUnit = .ounces) -> (title: String, body: String)? {
        WeeklyDigest.message(for: WeeklyDigest.weeks(until: fire, in: context, logbook: logbook, now: fire.addingTimeInterval(-3600), calendar: calendar), unit: unit)
    }

    func testOneBabyReadsAsBefore() throws {
        let mina = try baby("Mina")
        try log(mina, days: 1...14, feeds: 7, ounces: 3)
        let week = try XCTUnwrap(WeeklyDigest.weeks(until: fire, in: context, logbook: logbook, now: fire, calendar: calendar).first)
        let digest = try XCTUnwrap(digest())
        XCTAssertEqual(digest.title, "Mina's week")
        XCTAssertEqual(digest.body, "Mina this week: 49 feeds, 21 oz a day by bottle, 49 wet and 7 dirty diapers, 4h of sleep a day, longest stretch 4h.")
        XCTAssertEqual(digest.body, WeeklyDigest.text(this: week.this, last: week.last, unit: .ounces, babyName: "Mina"))
    }

    func testTwinsShareOneDigestWithTheirOwnNumbers() throws {
        try log(try baby("Mina"), days: 1...14, feeds: 7, ounces: 3)
        try log(try baby("Olivia"), days: 1...14, feeds: 8, ounces: 2.5)
        XCTAssertEqual(digest()?.title, "The week in numbers")
        XCTAssertEqual(digest()?.body, "Mina: 49 feeds, 21 oz a day, 4h sleep a day, 49 wet, 7 dirty\nOlivia: 56 feeds, 20 oz a day, 4h sleep a day, 56 wet, 7 dirty")
    }

    func testABabyWithAnEmptyWeekIsNotAllZeros() throws {
        try log(try baby("Mina"), days: 1...14, feeds: 7, ounces: 3)
        try log(try baby("Olivia"), days: 9...12, feeds: 7, ounces: 3)
        let body = try XCTUnwrap(digest()).body
        XCTAssertTrue(body.hasSuffix("\nOlivia: nothing logged"), body)
        XCTAssertFalse(body.contains(" 0 "), body)
    }

    /// The four-year-old whose log ended years ago isn't news every Sunday.
    func testABabyNobodyLogsAnymoreIsLeftOut() throws {
        _ = try baby("Leo")
        try log(try baby("Mina"), days: 1...14, feeds: 7, ounces: 3)
        XCTAssertEqual(digest()?.title, "Mina's week")
    }

    func testNothingLoggedMeansNoDigest() throws {
        _ = try baby("Mina")
        try log(try baby("Olivia"), days: 9...12, feeds: 7, ounces: 3)
        XCTAssertNil(digest())
    }

    /// Two evenings of logging aren't a daily average, and nursing has no amount.
    func testLeavesOutWhatTheLogCannotSay() throws {
        try log(try baby("Mina"), days: 1...14, feeds: 7, ounces: 3)
        try log(try baby("Olivia"), days: 1...2, feeds: 2, ounces: 3)
        let theo = try baby("Theo")
        var sleep = EntryDraft(kind: .sleep, startedAt: fire.addingTimeInterval(-2 * 86_400))
        sleep.endedAt = sleep.startedAt.addingTimeInterval(5 * 3600)
        try logbook.add(sleep, to: theo, in: context)
        let lines = try XCTUnwrap(digest()).body.components(separatedBy: "\n")
        XCTAssertEqual(lines[1], "Olivia: 4 feeds, 4 wet, 2 dirty")
        XCTAssertEqual(lines[2], "Theo: longest sleep 5h")
    }

    func testFitsOnTheLockScreen() throws {
        XCTAssertEqual(WeeklyDigest.lineCount("Mina: 49 feeds, 21 oz a day, 4h sleep a day\nOlivia: 56 feeds"), 3)
        var bodies: [String] = []
        for name in ["Mina", "Olivia", "Alexandra", "Maximilian", "Theodora"] {
            try log(try baby(name), days: 1...14, feeds: 10, ounces: 3.5)
            bodies.append(try XCTUnwrap(digest(.milliliters)).body)
        }
        for body in bodies.dropFirst() { XCTAssertLessThanOrEqual(WeeklyDigest.lineCount(body), 4, body) }
        // Every baby is there, by name, with the same numbers; fewer of them as babies are added.
        XCTAssertEqual(bodies[1], "Mina: 70 feeds, 1035 ml a day, 4h sleep a day, 70 wet, 7 dirty\nOlivia: 70 feeds, 1035 ml a day, 4h sleep a day, 70 wet, 7 dirty")
        XCTAssertEqual(bodies[2], "Alexandra: 70 feeds, 1035 ml a day\nMina: 70 feeds, 1035 ml a day\nOlivia: 70 feeds, 1035 ml a day")
        XCTAssertEqual(bodies[4], "Alexandra: 70 feeds; Maximilian: 70 feeds; Mina: 70 feeds; Olivia: 70 feeds; Theodora: 70 feeds")
    }
}
