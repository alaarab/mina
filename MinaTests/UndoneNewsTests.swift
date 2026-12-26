import CoreData
import UserNotifications
import XCTest
@testable import Mina

/// Kim logs a bottle by mistake and taps Undo. "Kim fed Mina" has to go from Sam's
/// Lock Screen, and only that. All that is known of a deleted entry is which one
/// of the store's it was.
final class UndoneNewsTests: XCTestCase {
    func testOnlyTheDeliveredDoseIsCorrectedSilently() throws {
        let logbook = Logbook(persistence: PersistenceController(inMemory: true)), context = logbook.persistence.container.viewContext
        let baby = try logbook.createBaby(name: "Mina", birthDate: .now, in: context)
        let dose = try logbook.add(EntryDraft(kind: .medicine), to: baby, in: context)
        (dose.deviceID, dose.loggedBy, dose.label) = ("other-phone", "Kim", "Tylenol · 5 ml")
        let old = PartnerAlerts.message(for: dose, unit: .milliliters)
        let content = UNMutableNotificationContent()
        (content.title, content.body, content.sound) = (old.title, old.body, .default)
        let key = PartnerAlerts.name(for: [dose.objectID])
        let sent = UNNotificationRequest(identifier: key, content: content, trigger: nil)
        let summary = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        dose.note = "After lunch"
        let unchanged = PartnerAlerts.corrections(for: [dose.objectID], delivered: [sent], in: context, allowed: false)
        XCTAssertTrue(unchanged.remove.isEmpty && unchanged.replace.isEmpty)
        dose.label = "Tylenol · 2.5 ml"
        let edits = PartnerAlerts.corrections(for: [dose.objectID], delivered: [sent, summary], in: context, allowed: true)
        XCTAssertEqual(edits.replace.map(\.identifier), [key])
        let corrected = try XCTUnwrap(edits.replace.first?.content)
        XCTAssertTrue(corrected.body.contains("Tylenol · 2.5 ml"))
        XCTAssertNil(corrected.sound)
        XCTAssertEqual(corrected.interruptionLevel, .passive)
        XCTAssertTrue(PartnerAlerts.corrections(for: [dose.objectID], delivered: [summary], in: context, allowed: true).replace.isEmpty)
        let quiet = PartnerAlerts.corrections(for: [dose.objectID], delivered: [sent, summary], in: context, allowed: false)
        XCTAssertEqual(quiet.remove, [key])
        XCTAssertTrue(quiet.replace.isEmpty)
    }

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
