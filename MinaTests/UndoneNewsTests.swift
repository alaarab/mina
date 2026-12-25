import CoreData
import XCTest
@testable import Mina

/// Kim logs a bottle by mistake and taps Undo. "Kim fed Mina" has to go from Sam's
/// Lock Screen, and only that. All that is known of a deleted entry is which one
/// of the store's it was.
final class UndoneNewsTests: XCTestCase {
    func testAnAlertGoesByItsEntry() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
        let undone = try logbook.add(EntryDraft(kind: .bottle), to: baby, in: context), other = try logbook.add(EntryDraft(kind: .bottle), to: baby, in: context)
        let told = PartnerAlerts.name(for: [undone.objectID]), id = undone.objectID
        XCTAssertFalse(undone.objectID.isTemporaryID, "saved, as every entry from iCloud is")
        try logbook.delete(undone, in: context)
        XCTAssertEqual(PartnerAlerts.name(for: [id]), told)
        XCTAssertNotEqual(PartnerAlerts.name(for: [other.objectID]), told)
        XCTAssertNotEqual(PartnerAlerts.name(for: [id, other.objectID]), PartnerAlerts.name(for: [id, other.objectID]), "a summary is about more than one entry, and stays")
    }
}
