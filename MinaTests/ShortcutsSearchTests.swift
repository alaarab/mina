import CoreData
import XCTest
@testable import Mina

/// Looking for an entry in Shortcuts. It read the newest 300 and searched those,
/// which is ten days or so: the note from the first visit was never found.
@MainActor
final class ShortcutsSearchTests: XCTestCase {
    private var logbook: Logbook!
    private var ada: Baby!, ben: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUp() async throws {
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        ada = try logbook.createBaby(name: "Ada", birthDate: .now, in: context)
        ben = try logbook.createBaby(name: "Ben", birthDate: .now, in: context)
        // Hers are newer than anything below, and more than are ever read.
        for index in 0..<320 { try log(.diaper, hours: Double(index) / 100, for: ada, save: false) }
        try Logbook.commit(context)
    }

    override func tearDown() async throws { (ada, ben, logbook) = (nil, nil, nil) }

    @discardableResult
    private func log(_ kind: EntryKind, hours: Double, for baby: Baby, save: Bool = true, _ configure: (inout EntryDraft) -> Void = { _ in }) throws -> LogEntry {
        var draft = EntryDraft(kind: kind, startedAt: .now.addingTimeInterval(-hours * 3600))
        draft.loggedBy = "Kim"
        configure(&draft)
        return try logbook.add(draft, to: baby, in: context, save: save)
    }

    func testWhatIsOlderThanTheNewestIsFound() async throws {
        let note = try log(.note, hours: 900, for: ada) { $0.note = "First visit, ask about the RASH" }
        let dose = try log(.medicine, hours: 800, for: ada) { $0.label = "Tylenol · 2.5 ml" }
        let bath = try log(.bath, hours: 700, for: ada)
        for (words, entry) in [("rash", note), ("first visit", note), ("acetaminophen", dose), ("bath", bath), ("bath Kim", bath)] {
            let found = try await LogEntryQuery.entries(matching: words, logbook: logbook)
            XCTAssertEqual(found.map(\.id), [try XCTUnwrap(entry.id)], words)
        }
        let none = try await LogEntryQuery.entries(matching: "ibuprofen", logbook: logbook)
        XCTAssertEqual(none.map(\.summary), [])
    }

    func testAMedicineAliasStillRequiresTheOtherSearchTerms() async throws {
        try log(.medicine, hours: 1, for: ben) { $0.label = "Tylenol · 2.5 ml" }
        let dose = try log(.medicine, hours: 2, for: ben) { $0.label = "Gave paracetamol for teething" }
        let found = try await LogEntryQuery.entries(matching: "acetaminophen teething", logbook: logbook)
        XCTAssertEqual(found.map(\.id), [try XCTUnwrap(dose.id)])
    }

    /// As the row says it, which no field in the store does.
    func testWhatOnlyTheRowSaysIsStillFound() async throws {
        let previous = Prefs.defaults.string(forKey: Prefs.unitKey)
        defer { Prefs.defaults.set(previous, forKey: Prefs.unitKey) }
        Prefs.defaults.set(VolumeUnit.ounces.rawValue, forKey: Prefs.unitKey)
        try log(.bottle, hours: 0, for: ben) { $0.amountML = 14 * VolumeUnit.millilitersPerOunce }
        let bottle = try log(.bottle, hours: 0, for: ben) { $0.amountML = 4 * VolumeUnit.millilitersPerOunce }
        try log(.bottle, hours: 0, for: ada) { $0.amountML = 4.5 * VolumeUnit.millilitersPerOunce }
        let amount = try await LogEntryQuery.entries(matching: "4 oz", logbook: logbook)
        XCTAssertEqual(amount.map(\.id), [try XCTUnwrap(bottle.id)])
        let words = bottle.title(unit: Prefs.unit)
        let found = try await LogEntryQuery.entries(matching: words, logbook: logbook)
        XCTAssertEqual(found.map(\.id), [try XCTUnwrap(bottle.id)], words)
    }

    func testDisplayedAmountAndAuthorMustMatchTheSameBottle() async throws {
        let previous = Prefs.defaults.string(forKey: Prefs.unitKey)
        defer { Prefs.defaults.set(previous, forKey: Prefs.unitKey) }
        Prefs.defaults.set(VolumeUnit.ounces.rawValue, forKey: Prefs.unitKey)
        let bottle = try log(.bottle, hours: 1, for: ben) { $0.amountML = 4 * VolumeUnit.millilitersPerOunce }
        try log(.bottle, hours: 0, for: ben) {
            $0.amountML = 4 * VolumeUnit.millilitersPerOunce
            $0.loggedBy = "Sam"
        }
        for query in ["4 oz by Kim", "4 oz by KÍM"] {
            let found = try await LogEntryQuery.entries(matching: query, logbook: logbook)
            XCTAssertEqual(found.map(\.id), [try XCTUnwrap(bottle.id)], query)
        }
    }

    /// Of a common word it is the newest, of each child, and every one once.
    func testACommonWordGivesTheNewestOnce() async throws {
        try log(.diaper, hours: 500, for: ben) { $0.diaper = .dirty }
        let found = try await LogEntryQuery.entries(matching: "diaper", logbook: logbook)
        XCTAssertEqual(Set(found.map(\.id)).count, found.count)
        XCTAssertEqual(Set(found.compactMap(\.babyName)), ["Ada", "Ben"])
        XCTAssertEqual(found.map(\.time), found.map(\.time).sorted(by: >))
        XCTAssertLessThanOrEqual(found.count, 301)
    }
}
