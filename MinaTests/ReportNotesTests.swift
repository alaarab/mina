import CoreData
import XCTest
@testable import Mina

/// What a parent wrote next to an entry reaches the pediatrician.
final class ReportNotesTests: XCTestCase {
    private var logbook: Logbook!
    private var context: NSManagedObjectContext!
    private var baby: Baby!
    private let calendar = Calendar.current

    override func setUpWithError() throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        context = logbook.persistence.container.viewContext
        baby = try logbook.createBaby(name: "Mina", birthDate: at(1, 0, month: 6), in: context)
    }

    private func at(_ day: Int, _ hour: Int, month: Int = 9) throws -> Date {
        try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)))
    }

    private func log(_ kind: EntryKind, _ date: Date, note: String = "", configure: (inout EntryDraft) -> Void = { _ in }) throws {
        var draft = EntryDraft(kind: kind, startedAt: date)
        draft.note = note
        configure(&draft)
        try logbook.add(draft, to: baby, in: context, save: false)
    }

    private func report() throws -> ReportContent {
        let now = try at(20, 12), entries = logbook.entries(for: baby, from: .distantPast, in: context)
        return ReportContent(babyName: "Mina", birthDate: baby.birthDate, age: "", stats: Array(TrendMath.stats(entries: entries, days: 14, now: now, calendar: calendar).suffix(8)),
                             entries: entries, growth: entries.filter { $0.kind == .growth }, milestones: entries.filter { $0.kind == .milestone }, unit: .milliliters, calendar: calendar)
    }

    private func lines(_ title: String) throws -> [String] { try report().sections.first { $0.title.hasPrefix(title) }?.lines ?? [] }

    func testANoteIsPrintedNextToWhatItIsAbout() throws {
        try log(.temperature, at(19, 3), note: "after Tylenol") { $0.temperatureC = 38.6 }
        try log(.medicine, at(19, 2), note: "threw it up") { $0.label = "Tylenol · 2.5 ml" }
        try log(.solid, at(19, 9), note: "hives") { $0.label = SolidMetadata.encode(food: "Egg", allergens: ["Egg"]) }
        try log(.growth, at(18, 9), note: "at the clinic") { $0.weightGrams = 5128 }
        let medicine = try lines("Medicine")
        XCTAssertTrue(medicine[0].hasSuffix(" · after Tylenol"), medicine[0])
        XCTAssertTrue(medicine[1].hasSuffix("Tylenol · 2.5 ml · threw it up"), medicine[1])
        XCTAssertTrue(try lines("Foods")[0].hasSuffix("Egg · Egg · hives"))
        XCTAssertTrue(try lines("Growth")[0].hasSuffix(" · at the clinic"))
        XCTAssertEqual(try lines("Notes on"), [], "each is printed once")
    }

    func testANoteOnADiaperIsNotLost() throws {
        try log(.diaper, at(19, 3), note: " a little blood in it ") { $0.diaper = .dirty }
        try log(.diaper, at(19, 7)) { $0.diaper = .wet }
        try log(.bottle, at(19, 8), note: "  ") { $0.amountML = 90 }
        try log(.note, at(19, 9), note: "Rash on her cheek")
        try log(.pumping, at(19, 10), note: "sore") { $0.amountML = 60 }
        let asides = try lines("Notes on")
        XCTAssertEqual(asides.count, 1)
        XCTAssertTrue(try XCTUnwrap(asides.first).hasSuffix(": Dirty diaper · a little blood in it"), "\(asides)")
        XCTAssertEqual(try lines("Notes and milestones").count, 1)
        XCTAssertTrue(try lines("Notes and milestones")[0].hasSuffix(": Rash on her cheek"))
    }

    func testVaccinesAndCheckupsAreListed() throws {
        try log(.vaccine, at(15, 10), note: "left thigh") { $0.label = "Flu shot" }
        try log(.checkup, at(16, 10)) { $0.label = "2-month checkup" }
        let visits = try lines("Checkups and vaccines")
        XCTAssertEqual(visits.count, 2)
        XCTAssertTrue(try XCTUnwrap(visits.first).hasSuffix(": 2-month checkup"), "\(visits)")
        XCTAssertTrue(try XCTUnwrap(visits.last).hasSuffix(": Flu shot · left thigh"), "\(visits)")
    }

    /// Sleep 3h, longest 9h, in the same row.
    func testALongestStretchOverTheDaysSleepIsExplained() throws {
        try log(.sleep, at(18, 13)) { $0.endedAt = $0.startedAt.addingTimeInterval(3600) }
        XCTAssertFalse(try XCTUnwrap(report().footnote).contains("Longest"))
        try log(.sleep, at(18, 21)) { $0.endedAt = $0.startedAt.addingTimeInterval(9 * 3600) }
        XCTAssertTrue(try XCTUnwrap(report().footnote).contains("Longest is a whole stretch"))
    }
}
