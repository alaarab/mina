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
        Prefs.defaults.set("Ala", forKey: Prefs.nameKey)
        logbook = Logbook(persistence: PersistenceController(inMemory: true))
        baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
    }

    override func tearDown() {
        Prefs.defaults.removeObject(forKey: Prefs.nameKey)
        baby = nil
        logbook = nil
    }

    /// The log lost its entries, Ala puts them back from a file, and moves a
    /// shift by half an hour. Kiley's block must still ring Kiley's phone.
    func testPuttingEntriesBackDoesNotHandThePartnersShiftToThisPhone() throws {
        for (name, phone) in [("Kiley", "kileys-phone"), ("Ala", Prefs.deviceID)] {
            var draft = EntryDraft(kind: .diaper)
            draft.loggedBy = name
            try logbook.add(draft, to: baby, in: context).deviceID = phone
        }
        try context.save()
        let kileys = ShiftBlock(name: "Kiley", deviceID: "kileys-phone", startMinute: 120, endMinute: 420)
        try Shifts.save([kileys], to: baby, in: context)
        let file = try Backup.exportData(baby: baby, in: context)
        for entry in logbook.entries(for: baby, from: .distantPast, in: context) { try logbook.delete(entry, in: context) }
        XCTAssertEqual(try Backup.importData(file, into: baby, in: context), 2)

        var moved = kileys
        moved.endMinute = 450
        try Shifts.save([moved], to: baby, in: context)
        XCTAssertEqual(Shifts.blocks(for: baby).map(\.deviceID), ["kileys-phone"])

        let entries = logbook.entries(for: baby, from: .distantPast, in: context)
        XCTAssertEqual(entries.first { $0.loggedBy == "Ala" }?.deviceID, Prefs.deviceID, "one's own stay one's own")
        XCTAssertEqual(entries.filter(\.isFromPartner).count, 0, "and nothing alerts as just logged by the partner")
    }
}
