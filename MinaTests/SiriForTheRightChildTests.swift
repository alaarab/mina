import CoreData
import XCTest
@testable import Mina

/// Ada is picked in Mina, and a shortcut asks about Ben.
@MainActor
final class SiriForTheRightChildTests: XCTestCase {
    private var logbook: Logbook!
    private var ada: Baby!, ben: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() async throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        ada = try logbook.createBaby(name: "Ada", birthDate: .now, in: context)
        ben = try logbook.createBaby(name: "Ben", birthDate: .now, in: context)
        Prefs.selectedBabyID = ada.id
    }

    override func tearDown() async throws {
        Prefs.selectedBabyID = nil
        (ada, ben, logbook) = (nil, nil, nil)
    }

    private func bottle(_ milliliters: Double, minutes: Double = 0) -> EntryDraft {
        var draft = EntryDraft(kind: .bottle, startedAt: .now.addingTimeInterval(-minutes * 60))
        draft.amountML = milliliters
        return draft
    }

    func testBensDayStaysBens() async throws {
        try logbook.add(bottle(90), to: ada, in: context)
        try logbook.add(bottle(120), to: ben, in: context)
        try logbook.add(bottle(150), to: ben, in: context)
        let his = try await DaySummaryEntity.load(day: .now, babyID: ben.id, logbook: logbook)
        XCTAssertEqual(his.feeds, 2)
        // A shortcut keeps the id, and iOS asks for the day behind it later.
        let again = try await DaySummaryQuery.days([his.id], logbook: logbook)
        XCTAssertEqual(again.map(\.id), [his.id])
        XCTAssertEqual(again.map(\.feeds), [2])
        XCTAssertTrue(again.first?.spoken.hasPrefix("Ben had 2 feeds") == true, "\(again.map(\.spoken))")
    }

    /// Saved by 1.1.1, which wrote only the day.
    func testAnOldIdIsStillTheBabyPicked() async throws {
        try logbook.add(bottle(90), to: ada, in: context)
        let old = ISO8601DateFormatter().string(from: Calendar.current.startOfDay(for: .now))
        let days = try await DaySummaryQuery.days([old, "not a day"], logbook: logbook)
        XCTAssertEqual(days.map(\.id), [old], "what iOS asked for")
        XCTAssertTrue(days.first?.spoken.hasPrefix("Ada had 1 feed") == true, "\(days.map(\.spoken))")
    }

    /// Never the other child's numbers in place of his.
    func testADayOfALogThatIsGoneSaysSo() async throws {
        let gone = DaySummaryEntity(day: .now, summary: DaySummary(), unit: .ounces, babyName: "Cleo", babyID: UUID()).id
        do {
            let days = try await DaySummaryQuery.days([gone], logbook: logbook)
            XCTFail("\(days.map(\.spoken))")
        } catch LogbookError.logGone {}
        XCTAssertNil(DaySummaryEntity.parts(of: "2026-05-01T04:00:00Z|nobody"))
    }

    func testBensBottleIsFoundWhileAdaIsPicked() async throws {
        try logbook.add(bottle(90, minutes: 5), to: ada, in: context)
        let his = try XCTUnwrap(try logbook.add(bottle(120, minutes: 2), to: ben, in: context).id)
        let found = try await LogEntryQuery.entries(where: NSPredicate(format: "id IN %@", [his]), logbook: logbook)
        XCTAssertEqual(found.map(\.id), [his])
        let newest = try await LogEntryQuery.entries(newest: 10, logbook: logbook)
        XCTAssertEqual(newest.map(\.babyName), ["Ben", "Ada"], "newest first")
        XCTAssertTrue(newest[0].subtitle.hasPrefix("Ben, "), newest[0].subtitle)
    }

    func testWithOneBabyNobodyIsNamed() async throws {
        let one = Logbook(persistence: PersistenceController(inMemory: true)), view = one.persistence.container.viewContext
        let mina = try one.createBaby(name: "Mina", birthDate: .now, in: view)
        Prefs.selectedBabyID = mina.id
        try one.add(bottle(90), to: mina, in: view)
        let entries = try await LogEntryQuery.entries(newest: 10, logbook: one)
        XCTAssertEqual(entries.map(\.babyName), [nil])
    }
}
