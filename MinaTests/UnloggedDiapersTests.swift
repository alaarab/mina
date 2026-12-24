import CoreData
import XCTest
@testable import Mina

/// A family that writes down feeds and never a diaper was told every evening
/// that fewer than six wet ones is worth a call.
final class UnloggedDiapersTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var baby: Baby!
    private var saved: [Goal.Kind: Double] = [:]
    private let calendar = Calendar.current
    /// Ten in the evening.
    private var now: Date { at(0, 22) }

    override func setUpWithError() throws {
        saved = Goals.custom()
        Goals.setCustom([:])
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: at(-300, 0), in: context)
        for day in -10...0 { for hour in [7, 12, 17, 21] { try log(.bottle, at(day, hour)) } }
    }
    override func tearDown() { Goals.setCustom(saved); baby = nil; logbook = nil }

    private func at(_ day: Int, _ hour: Int) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: day, to: Date(timeIntervalSince1970: 1_780_000_000))!)!
    }

    private func log(_ kind: EntryKind, _ date: Date, _ diaper: DiaperKind = .wet) throws {
        var draft = EntryDraft(kind: kind, startedAt: date)
        if kind == .bottle { draft.amountML = 90 }
        if kind == .diaper { draft.diaper = diaper }
        try logbook.add(draft, to: baby, in: context, save: false)
    }

    /// The way Today asks.
    private func goals(_ ageDays: Int) throws -> [Goal] {
        let summary = DaySummary(entries: logbook.entries(for: baby, from: at(-1, 0), in: context), day: now, now: now)
        return Goals.evaluate(summary: summary, lastFeed: at(0, 21), stage: Guidance.stage(forAgeDays: ageDays), ageDays: ageDays,
                              logsDiapers: logbook.logsDiapers(for: baby, now: now, in: context), unit: .ounces, now: now)
    }
    private func warning(_ ageDays: Int) throws -> String? { Goals.concern(try goals(ageDays), ageDays: ageDays) }
    private func row(_ kind: Goal.Kind, _ ageDays: Int) throws -> Goal? { try goals(ageDays).first { $0.kind == kind } }

    func testUnderTwoWeeksItAlwaysShowsAndSaysWhatIsKnown() throws {
        let known = "No wet diapers logged today. Fewer than 6 after day 5 is worth a call to the pediatrician."
        XCTAssertEqual(try warning(6), known)
        XCTAssertEqual(try warning(13), known)
        XCTAssertEqual(try row(.wet, 13)?.detail, "0 of 6 · short today")
        XCTAssertNil(try warning(4))
        try log(.diaper, at(0, 9))
        XCTAssertEqual(try warning(6), "Fewer than 6 wet diapers after day 5 is worth a call to the pediatrician.")
    }

    func testAFamilyThatLogsNoDiapersIsLeftAlone() throws {
        for age in [14, 20, 90, 182] {
            XCTAssertNil(try warning(age), "\(age) days")
            XCTAssertEqual(try row(.wet, age)?.status, .onTrack)
        }
        XCTAssertEqual(try row(.wet, 20)?.detail, "none logged yet · goal of 6")
        XCTAssertEqual(try row(.dirty, 20)?.detail, "none logged yet · goal of 1")
        XCTAssertEqual(try row(.dirty, 20)?.status, .onTrack)
        XCTAssertEqual(try row(.wet, 90)?.detail, "none logged yet · goal of 5")
    }

    /// One of any kind in the last seven days, today included, and none today is worth saying.
    func testAFamilyThatDoesIsWarned() throws {
        let known = "No wet diapers logged today. Fewer than 5 after day 5 is worth a call to the pediatrician."
        try log(.diaper, at(-7, 23))
        XCTAssertNil(try warning(90), "eight days ago")
        try log(.diaper, at(-6, 1), .dirty)
        XCTAssertEqual(try warning(90), known)
        XCTAssertEqual(try row(.wet, 90)?.detail, "0 of 5 · short today")
        XCTAssertEqual(try row(.dirty, 20)?.detail, "0 of 1 · short today")
    }

    func testADirtyOneTodayIsNotNoneLogged() throws {
        try log(.diaper, at(0, 9), .dirty)
        XCTAssertEqual(try warning(20), "No wet diapers logged today. Fewer than 6 after day 5 is worth a call to the pediatrician.")
        XCTAssertEqual(try row(.dirty, 20)?.status, .done)
    }

    /// A twin whose diapers are logged doesn't answer for the other one.
    func testItIsAskedOfOneBaby() throws {
        let twin = try logbook.createBaby(name: "Kiley", birthDate: at(-90, 0), in: context)
        var draft = EntryDraft(kind: .diaper, startedAt: at(-1, 9))
        draft.diaper = .wet
        try logbook.add(draft, to: twin, in: context, save: false)
        XCTAssertTrue(logbook.logsDiapers(for: twin, now: now, in: context))
        XCTAssertFalse(logbook.logsDiapers(for: baby, now: now, in: context))
    }
}
