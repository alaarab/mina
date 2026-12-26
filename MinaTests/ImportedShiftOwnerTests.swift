import CoreData
import XCTest
@testable import Mina

/// A file says who logged an entry, not on which phone. Shifts go by the phone:
/// 1.1.1 by nothing else.
final class ImportedShiftOwnerTests: XCTestCase {
    private var logbook: Logbook!
    private var baby: Baby!
    private var context: NSManagedObjectContext { logbook.persistence.container.viewContext }

    override func setUpWithError() throws {
        Prefs.defaults.set("Sam", forKey: Prefs.nameKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
    }

    override func tearDown() {
        Prefs.defaults.removeObject(forKey: Prefs.nameKey)
        baby = nil
        logbook = nil
    }

    /// The log lost its entries, Sam puts them back from a file, and moves a
    /// shift by half an hour. Kim's block must still ring Kim's phone.
    func testPuttingEntriesBackDoesNotHandThePartnersShiftToThisPhone() throws {
        for (name, phone) in [("Kim", "kims-phone"), ("Sam", Prefs.deviceID)] {
            var draft = EntryDraft(kind: .diaper)
            draft.loggedBy = name
            try logbook.add(draft, to: baby, in: context).deviceID = phone
        }
        try context.save()
        let kims = ShiftBlock(name: "Kim", deviceID: "kims-phone", startMinute: 120, endMinute: 420)
        try Shifts.save([kims], to: baby, in: context)
        let file = try Backup.exportData(baby: baby, in: context)
        for entry in logbook.entries(for: baby, from: .distantPast, in: context) { try logbook.delete(entry, in: context) }
        XCTAssertEqual(try Backup.importData(file, into: baby, in: context), 2)

        var moved = kims
        moved.endMinute = 450
        try Shifts.save([moved], to: baby, in: context)
        XCTAssertEqual(Shifts.blocks(for: baby).map(\.deviceID), ["kims-phone"])

        let entries = logbook.entries(for: baby, from: .distantPast, in: context)
        XCTAssertEqual(entries.first { $0.loggedBy == "Sam" }?.deviceID, Prefs.deviceID, "one's own stay one's own")
        XCTAssertEqual(entries.filter(\.isFromPartner).count, 0, "and nothing alerts as just logged by the partner")
        XCTAssertNil(try logbook.undoLastEntry(for: baby, in: context), "even Sam's came from the file")
    }
}
