import CoreData
import XCTest
@testable import Mina

/// What was left of the places where Mina said two things about the same day.
final class NothingLoggedTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private let calendar = Calendar.current
    /// Thursday the 24th, noon.
    private var now: Date { at(24, 12) }

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        // Ten weeks old.
        baby = try logbook.createBaby(name: "Mina", birthDate: at(-46, 0), in: context)
    }

    override func tearDown() { (logbook, baby) = (nil, nil) }

    private func at(_ day: Int, _ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour))! }

    @discardableResult
    private func log(_ kind: EntryKind, _ start: Date, ml: Double = 0) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: start)
        draft.amountML = ml
        return try logbook.add(draft, to: baby, in: context, save: false)
    }

    private var today: DaySummary { DaySummary(entries: logbook.entries(for: baby, from: at(24, 0), in: context), day: now, now: now) }

    /// She refused it. The tile said "1" and under it "nothing yet".
    func testARefusedBottleIsAFeedOfNothing() throws {
        XCTAssertEqual(today.feedDetail(unit: .ounces), "nothing yet")
        try log(.bottle, at(24, 8))
        XCTAssertEqual(today.feedDetail(unit: .ounces), "0 oz")
        XCTAssertEqual(today.feedDetail(unit: .milliliters), "0 ml")
        try log(.nursing, at(24, 9))
        XCTAssertEqual(today.feedDetail(unit: .ounces), "1 nursed")
        try log(.bottle, at(24, 10), ml: 3 * VolumeUnit.millilitersPerOunce)
        XCTAssertEqual(today.feedDetail(unit: .ounces), "3 oz · 1 nursed")
    }

    /// History said "Wet" and the spreadsheet nothing, so her pediatrician counted one less.
    func testADiaperThatDoesNotSayIsWetInTheSpreadsheetToo() throws {
        try log(.diaper, at(24, 8)).diaperRaw = nil
        try log(.diaper, at(24, 9)).diaperRaw = "soaked"
        try log(.diaper, at(24, 10)).diaperRaw = "both"
        try log(.bottle, at(24, 11), ml: 60)
        let lines = String(decoding: try Backup.csvData(baby: baby, in: context), as: UTF8.self).components(separatedBy: "\r\n").filter { !$0.isEmpty }
        let column = try XCTUnwrap(lines.first?.components(separatedBy: ",").firstIndex(of: "diaper"))
        XCTAssertEqual(lines.dropFirst().map { $0.components(separatedBy: ",")[column] }.sorted(), ["", "both", "wet", "wet"])
        XCTAssertEqual(today.wet, 3)
    }

    /// Today: "none logged yet · goal of 6". Siri and the widget said 0 of 6 wet, every day, of a family that logs only feeds.
    func testSiriHasNoDiaperGoalWhereNobodyLogsDiapers() throws {
        try log(.bottle, at(24, 8), ml: 100)
        func goals() -> [Goal] {
            Goals.evaluate(summary: today, lastFeed: at(24, 8), stage: baby.guideStage(on: now), ageDays: baby.ageDays(on: now), logsDiapers: logbook.logsDiapers(for: baby, now: now, in: context), unit: .ounces, now: now)
        }
        XCTAssertEqual(goals().filter(\.noneLogged).map(\.kind), [.wet])
        XCTAssertFalse(Goals.spoken(goals()).contains("wet"), Goals.spoken(goals()))
        XCTAssertTrue(Goals.spoken(goals()).hasPrefix("1 of "), Goals.spoken(goals()))
        // One, days ago, and it is a goal again.
        try log(.diaper, at(19, 8))
        XCTAssertEqual(goals().filter(\.noneLogged), [])
        XCTAssertTrue(Goals.spoken(goals()).contains("0 of 6 wet"), Goals.spoken(goals()))
    }

    /// In her first two weeks it is said either way: then it may be about her.
    func testANewbornsDiapersAreAlwaysSaid() throws {
        let stage = Guidance.stage(forAgeDays: 9)
        let goals = Goals.evaluate(summary: today, lastFeed: nil, stage: stage, ageDays: 9, logsDiapers: false, unit: .ounces, now: now)
        XCTAssertEqual(goals.filter(\.noneLogged), [])
        XCTAssertTrue(Goals.spoken(goals).contains("0 of 6 wet"), Goals.spoken(goals))
    }
}
