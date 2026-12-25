import CoreData
import XCTest
@testable import Mina

/// Both parents came home from the visit and ticked it, each on their own
/// phone, before the two had heard from each other. That is two entries.
final class TickedTwiceTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }
    private var baby: Baby!
    private let calendar = Calendar.current

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: at(18, 0, month: 7), in: context)
    }
    override func tearDown() { baby = nil; logbook = nil }

    private func at(_ day: Int, _ hour: Int, month: Int = 9) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
    }

    @discardableResult
    private func log(_ kind: EntryKind, _ label: String, _ date: Date, note: String = "") throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: date)
        draft.label = label
        draft.note = note
        return try logbook.add(draft, to: baby, in: context, save: false)
    }

    private func visits() throws -> [String] {
        let now = try at(20, 12), entries = logbook.entries(for: baby, from: .distantPast, in: context)
        return ReportContent(babyName: "Mina", birthDate: baby.birthDate, age: "", stats: Array(TrendMath.stats(entries: entries, days: 14, now: now, calendar: calendar).suffix(8)),
                             entries: entries, growth: [], milestones: [], unit: .milliliters, calendar: calendar)
            .sections.first { $0.title.hasPrefix("Checkups and vaccines") }?.lines ?? []
    }

    private func day(_ day: Int) throws -> String { try at(day, 12).formatted(date: .abbreviated, time: .omitted) }

    // MARK: The report

    func testAVisitTickedOnBothPhonesIsOneLine() throws {
        try log(.vaccine, "2-month vaccines", at(18, 10), note: "left thigh")
        try log(.vaccine, "2-month vaccines", at(19, 9), note: "slept all afternoon")
        try log(.checkup, "2-month checkup", at(18, 10))
        try log(.checkup, "2-month checkup", at(18, 11))
        XCTAssertEqual(try visits().sorted(), ["\(try day(18)): 2-month checkup", "\(try day(18)): 2-month vaccines · left thigh · slept all afternoon"], "the earlier day, and both notes")
        XCTAssertEqual(logbook.entries(for: baby, from: .distantPast, in: context).count, 4, "nothing is deleted")
    }

    func testTheSameNoteIsPrintedOnce() throws {
        try log(.checkup, "2-month checkup", at(18, 10), note: "5.1 kg")
        try log(.checkup, "2-month checkup", at(18, 11), note: "5.1 kg ")
        XCTAssertEqual(try visits(), ["\(try day(18)): 2-month checkup · 5.1 kg"])
    }

    /// Those on the schedule come once. What a parent typed can come again: a
    /// newborn is weighed twice in two weeks, and a flu shot has two doses.
    func testVisitsOfTheSameNameOnOtherDaysStay() throws {
        try log(.checkup, "Weight check", at(10, 9), note: "3.1 kg")
        try log(.checkup, "Weight check", at(17, 9), note: "3.4 kg")
        try log(.checkup, "Weight check", at(17, 10), note: "back to birth weight")
        try log(.checkup, "", at(18, 9))
        try log(.checkup, "", at(18, 15))
        XCTAssertEqual(try visits(), ["\(try day(18)): Checkup", "\(try day(18)): Checkup",
                                      "\(try day(17)): Weight check · 3.4 kg · back to birth weight", "\(try day(10)): Weight check · 3.1 kg"])
    }

    func testAVaccineIsNotAVisit() throws {
        try log(.checkup, "2-month vaccines", at(18, 10))
        try log(.vaccine, "2-month vaccines", at(18, 10))
        XCTAssertEqual(try visits().count, 2)
    }

    // MARK: Milestones

    /// Both ticked it the evening she rolled over, and one set the day it was: the
    /// row and the report went on showing the other's.
    func testAMilestoneShowsTheDayOneOfThemWasPutRight() throws {
        let list = Development.checklist(birthDate: baby.birthDate, on: try at(20, 12), calendar: calendar)
        let item = try XCTUnwrap(list.milestones.first?.items.first), label = list.label(item)
        let one = try log(.milestone, label, at(19, 9)), other = try log(.milestone, label, at(19, 10))
        func shown() -> Tick? { Tick.all(.milestone, among: logbook.entries(for: baby, from: .distantPast, in: context))[label] }
        XCTAssertEqual(shown()?.text, "\(try day(19)) · logged twice")
        other.startedAt = try at(12, 10)
        XCTAssertEqual(shown()?.entry, other)
        XCTAssertEqual(shown()?.text, "\(try day(12)) · logged twice")
        XCTAssertEqual(try development().filter { $0.hasPrefix("Ticked") }, ["Ticked \(try day(12)): \(item)"])

        context.delete(other)
        try context.save()
        XCTAssertEqual(shown()?.entry, one)
        XCTAssertEqual(shown()?.text, try day(19))
        context.delete(one)
        try context.save()
        XCTAssertNil(shown())
    }

    func testTheReportListsTheNewestFirst() throws {
        let list = Development.checklist(birthDate: baby.birthDate, on: try at(20, 12), calendar: calendar)
        let items = Array(try XCTUnwrap(list.milestones.first?.items).prefix(3))
        for (item, on) in zip(items, [15, 18, 12]) { try log(.milestone, list.label(item), at(on, 10)) }
        XCTAssertEqual(try development().filter { $0.hasPrefix("Ticked") }, ["Ticked \(try day(18)): \(items[1])", "Ticked \(try day(15)): \(items[0])", "Ticked \(try day(12)): \(items[2])"])
    }

    private func development() throws -> [String] {
        let now = try at(20, 12), entries = logbook.entries(for: baby, from: .distantPast, in: context)
        return ReportContent(babyName: "Mina", birthDate: baby.birthDate, age: "", stats: Array(TrendMath.stats(entries: entries, days: 14, now: now, calendar: calendar).suffix(8)),
                             entries: entries, growth: [], milestones: entries.filter { $0.kind == .milestone }, unit: .milliliters, calendar: calendar)
            .sections.first { $0.title.hasPrefix("Development") }?.lines ?? []
    }

    // MARK: Visits & vaccines

    private func done(_ id: String) throws -> (entry: LogEntry, text: String)? {
        CareSchedule.done(try XCTUnwrap(CareSchedule.items.first { $0.id == id }), among: logbook.entries(for: baby, from: .distantPast, in: context))
    }

    /// It showed the newest copy, so giving one the day of the visit changed nothing on the list.
    func testTheListShowsTheDayOneOfThemWasPutRight() throws {
        XCTAssertNil(try done("vaccines-2m"))
        let one = try log(.vaccine, "2-month vaccines", at(19, 9)), other = try log(.vaccine, "2-month vaccines", at(19, 10))
        XCTAssertEqual(try done("vaccines-2m")?.text, "Done \(try day(19)) · logged twice")
        other.startedAt = try at(17, 10)
        XCTAssertEqual(try done("vaccines-2m")?.entry, other)
        XCTAssertEqual(try done("vaccines-2m")?.text, "Done \(try day(17)) · logged twice")

        // Deleted one: it's still ticked, and the row had said why.
        context.delete(other)
        try context.save()
        XCTAssertEqual(try done("vaccines-2m")?.entry, one)
        XCTAssertEqual(try done("vaccines-2m")?.text, "Done \(try day(19))")
        XCTAssertNil(try done("checkup-2m"))
    }
}
